# Changelog

All notable changes to nvModern are listed here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and versions follow
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.2.0] - 2026-12-25

### Changed

- The ⌘K palette is now Liquid Glass on macOS 26. It sits near the top of the
  window and glides between a narrow size for actions and a wide one for files.
  The search field has a clear button, matches are highlighted in titles, and
  the note and action you have picked share one chip.

## [2.1.0] - 2026-12-03

### Changed

- Compact Toolbar is now Minimal Mode (View menu, or `workspace.minimalMode.toggle`).
  It removes every toolbar button instead of shrinking them, leaving only the
  traffic lights and tabs. Their commands stay on menus, shortcuts and the
  palette. If you had Compact Toolbar on, Minimal Mode starts on.
- Miller columns fit the window instead of scrolling sideways. When there are
  more columns than fit, the deepest ones are shown and stretched to fill the
  width, so no column is cut off and no blank space trails them. A preview
  takes whatever width the columns leave.
- The `workspace.toolbar.compact.toggle` action is renamed to
  `workspace.minimalMode.toggle`. Update any keybinding or script that calls
  the old name.

## [2.0.0] - 2026-11-05

The first public release.

### Added

- Markdown and Org mode editing with callouts, tables, footnotes, LaTeX,
  Mermaid diagrams, wikilinks, block references and editable transclusions.
- A ⌘K palette that finds notes and then acts on them: open, refile, rename,
  quote into the current note, and batch actions on several notes.
- Live calc blocks with units, exact fractions, complex numbers, symbolic
  algebra, list comprehensions and inline plots.
- A native CSV spreadsheet, PDF and EPUB readers, Excalidraw canvases and
  Markdown diffs.
- Full-text search across notes and PDFs, with facet filters such as `ext:pdf`.
- A built-in MCP server with 27 tools, an action socket and the `nv3` CLI.
- Margin notes and questions you can leave for your AI agent, in Markdown, Org,
  plain text and PDF.
- Ten typographic themes, user themes in CSS, JavaScript plugins and a single
  config file.
- Automatic updates through Sparkle for signed releases.

[Unreleased]: https://github.com/pier20-ai/nvmodern/compare/v2.2.0...HEAD
[2.2.0]: https://github.com/pier20-ai/nvmodern/compare/v2.1.0...v2.2.0
[2.1.0]: https://github.com/pier20-ai/nvmodern/compare/v2.0.0...v2.1.0
[2.0.0]: https://github.com/pier20-ai/nvmodern/releases/tag/v2.0.0
