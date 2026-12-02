import { defineConfig } from "vite";

export default defineConfig({
  base: "./",
  build: {
    target: "es2022",
    outDir: "dist",
    assetsDir: "assets",
    // Mermaid is large and loaded on demand; keep the warning meaningful.
    chunkSizeWarningLimit: 900,
  },
});
