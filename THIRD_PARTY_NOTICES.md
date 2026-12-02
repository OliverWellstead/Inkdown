# Third-party notices

## SwiftMath

Inkdown renders LaTeX with [SwiftMath](https://github.com/mgriebling/SwiftMath), a Swift port of iosMath.

SwiftMath is distributed under the MIT license. Copyright (c) 2022 Michael Griebling and contributors; iosMath Copyright (c) 2013 Kostub Deshmukh.

The full SwiftMath license is copied into `Inkdown.app/Contents/Resources/SwiftMath-LICENSE.txt` when packaging, and the bundled math fonts include their own license files in `SwiftMath_SwiftMath.bundle/mathFonts.bundle/`.

## MarkdownEngine

Inkdown's in-place markdown editing is built on [swift-markdown-engine](https://github.com/nodes-app/swift-markdown-engine), a TextKit 2 markdown editor by the nodes-app contributors.

MarkdownEngine is distributed under the Apache License, Version 2.0. The full license is copied into `Inkdown.app/Contents/Resources/MarkdownEngine-LICENSE.txt` when packaging.

## highlight.js

In-place fenced code blocks are coloured by [highlight.js](https://highlightjs.org/), supplied through MarkdownEngineCodeBlocks. The highlight.js license is retained in the `MarkdownEngine_MarkdownEngineCodeBlocks.bundle` resource copied into the app.

## Mermaid

Mermaid diagrams are rendered by [Mermaid](https://github.com/mermaid-js/mermaid), bundled locally as `macos/full/Inkdown/Resources/mermaid.min.js`.

Mermaid is distributed under the MIT license. Copyright (c) Knut Sveidqvist and contributors. The minified bundle retains the upstream dependency and license notices in its footer.
