import { defineConfig } from "vite";

// Tauri 开发时 WebView 通过固定端口访问 Vite，端口不可随意变动
export default defineConfig({
  clearScreen: false,
  server: {
    port: 5183,
    strictPort: true,
    host: "127.0.0.1",
    watch: {
      ignored: ["**/src-tauri/**"],
    },
  },
  build: {
    outDir: "dist",
    emptyOutDir: true,
    target: "chrome110",
    sourcemap: false,
  },
});
