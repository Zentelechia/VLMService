# SuperFoldersSmolService - Describe images with SmolVLM-256M-Instruct (MLX, macOS)

Minimal high-performance macOS service written in Swift that:

- Loads SmolVLM-256M-Instruct (MLX format)
- Accepts HTTP POST requests
- Describes images
- Supports up to 10 concurrent inferences
- Runs locally on Apple Silicon using MLX + Metal

---

## Architecture

- Swift + SwiftNIO HTTP server
- MLX Swift LM for inference
- Actor-based worker pool (10 workers)
- Automatic image resize to 512x512 for SmolVLM compatibility
- Metal backend (Apple GPU)

---

## Requirements

- macOS 14+
- Apple Silicon (M1 / M2 / M3)
- Xcode 15+
- Swift 5.9+
- Metal enabled

---

## Build

From project root:

```bash
swift build -c release

