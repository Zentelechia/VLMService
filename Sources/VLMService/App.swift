import Foundation
import NIO
import NIOHTTP1

import MLXLMCommon
import MLXVLM

// MARK: - DTO

private struct InferRequest: Decodable {
    let image_path: String
    let prompt: String?
}

private struct InferResponse: Encodable {
    let text: String
}

// MARK: - VLM Worker (one model per actor)

private actor VLMWorker {
    private let session: ChatSession

    init(modelID: String) async throws {
        let model = try await loadModel(id: modelID)
        self.session = ChatSession(model)
    }

    func infer(imagePath: String, prompt: String) async throws -> String {
        let inputURL = URL(fileURLWithPath: imagePath)

        let resizedURL = try forceResizeTo512PNG(inputURL: inputURL)
        defer { try? FileManager.default.removeItem(at: resizedURL) }

        return try await session.respond(
            to: prompt,
            image: .url(resizedURL),
            video: nil
        )
    }

}

// MARK: - Pool (limits concurrent inference to N)

private actor VLMWorkerPool {
    private var idle: [VLMWorker]
    private var waiters: [CheckedContinuation<VLMWorker, Never>] = []

    init(workers: [VLMWorker]) {
        self.idle = workers
    }

    func acquire() async -> VLMWorker {
        if let w = idle.popLast() { return w }
        return await withCheckedContinuation { (cont: CheckedContinuation<VLMWorker, Never>) in
            waiters.append(cont)
        }
    }

    func release(_ w: VLMWorker) {
        if !waiters.isEmpty {
            let cont = waiters.removeFirst()
            cont.resume(returning: w)
        } else {
            idle.append(w)
        }
    }
}

// MARK: - HTTP

private final class HTTPHandler: ChannelInboundHandler {
    typealias InboundIn = HTTPServerRequestPart
    typealias OutboundOut = HTTPServerResponsePart

    private let pool: VLMWorkerPool

    private var head: HTTPRequestHead?
    private var bodyBuffer: ByteBuffer?

    init(pool: VLMWorkerPool) {
        self.pool = pool
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let part = unwrapInboundIn(data)

        switch part {
        case .head(let h):
            head = h
            bodyBuffer = context.channel.allocator.buffer(capacity: 0)

        case .body(var buf):
            bodyBuffer?.writeBuffer(&buf)

        case .end:
            let h = head
            let bodyData: Data = {
                guard var b = bodyBuffer else { return Data() }
                let bytes = b.readBytes(length: b.readableBytes) ?? []
                return Data(bytes)
            }()

            Task {
                await self.handleRequest(context: context, head: h, body: bodyData)
            }
        }
    }

    private func handleRequest(context: ChannelHandlerContext, head: HTTPRequestHead?, body: Data) async {
        guard let head else {
            respondError(context: context, status: .badRequest, message: "missing_head")
            return
        }

        guard head.method == .POST, head.uri == "/infer" else {
            respondError(context: context, status: .notFound, message: "not_found")
            return
        }

        guard !body.isEmpty else {
            respondError(context: context, status: .badRequest, message: "empty_body")
            return
        }

        do {
            let req = try JSONDecoder().decode(InferRequest.self, from: body)
            let prompt = (req.prompt?.isEmpty == false) ? req.prompt! : "Describe this image."

            let worker = await pool.acquire()
            defer { Task { await pool.release(worker) } }

            let text = try await worker.infer(imagePath: req.image_path, prompt: prompt)

            let resp = InferResponse(text: text)
            let data = try JSONEncoder().encode(resp)
            writeJSONData(context: context, status: .ok, data: data)
        } catch {
            respondError(context: context, status: .badRequest, message: String(describing: error))
        }
    }

    private func writeJSONData(context: ChannelHandlerContext, status: HTTPResponseStatus, data: Data) {
        context.eventLoop.execute {
            var buffer = context.channel.allocator.buffer(capacity: data.count)
            buffer.writeBytes(data)

            var headers = HTTPHeaders()
            headers.add(name: "content-type", value: "application/json; charset=utf-8")
            headers.add(name: "content-length", value: "\(data.count)")

            let head = HTTPResponseHead(version: .http1_1, status: status, headers: headers)
            context.write(self.wrapOutboundOut(.head(head)), promise: nil)
            context.write(self.wrapOutboundOut(.body(.byteBuffer(buffer))), promise: nil)
            context.writeAndFlush(self.wrapOutboundOut(.end(nil)), promise: nil)
        }
    }

    private func respondError(context: ChannelHandlerContext, status: HTTPResponseStatus, message: String) {
        let safe = message
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let json = #"{"error":"\#(safe)"}"#
        writeJSONData(context: context, status: status, data: Data(json.utf8))
    }
}

// MARK: - Swift 6 safe NIO shutdown

private func shutdownGracefullyAsync(_ group: EventLoopGroup) async throws {
    try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
        group.shutdownGracefully { error in
            if let error {
                cont.resume(throwing: error)
            } else {
                cont.resume(returning: ())
            }
        }
    }
}

// MARK: - Entry

@main
struct App {
    static func main() async throws {
        let modelID = "mlx-community/SmolVLM2-256M-Video-Instruct-mlx"
        let maxConcurrent = 10

        var workers: [VLMWorker] = []
        workers.reserveCapacity(maxConcurrent)
        for _ in 0..<maxConcurrent {
            workers.append(try await VLMWorker(modelID: modelID))
        }
        let pool = VLMWorkerPool(workers: workers)

        let group = MultiThreadedEventLoopGroup(numberOfThreads: System.coreCount)

        do {
            let bootstrap = ServerBootstrap(group: group)
                .serverChannelOption(ChannelOptions.backlog, value: 256)
                .serverChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)
                .childChannelInitializer { channel in
                    channel.pipeline.configureHTTPServerPipeline().flatMap {
                        channel.pipeline.addHandler(HTTPHandler(pool: pool))
                    }
                }
                .childChannelOption(ChannelOptions.socketOption(.so_reuseaddr), value: 1)

            let channel = try await bootstrap.bind(host: "127.0.0.1", port: 8080).get()
            print("Listening on http://127.0.0.1:8080 - POST /infer - concurrency=\(maxConcurrent)")

            try await channel.closeFuture.get()
        } catch {
            try? await shutdownGracefullyAsync(group)
            throw error
        }

        try await shutdownGracefullyAsync(group)
    }
}

