# Contributing

Thanks for helping improve RouteLens.

## Before you start

- Open an issue for substantial changes so the approach can be discussed first.
- Report suspected vulnerabilities privately as described in `SECURITY.md`; do not open a public issue.
- Keep changes focused. Refactors and behavior changes should be separate pull requests when practical.

## Development

Requirements and build instructions are in `README.md`. The short version:

```bash
xcodegen generate
open RouteLens.xcodeproj
```

Run the package tests and the hosted app tests:

```bash
swift test --package-path Packages/RouteLensCore
swift test --package-path Packages/RouteLensPresentation

DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer xcodebuild \
  -project RouteLens.xcodeproj \
  -scheme RouteLens \
  -destination 'platform=macOS' \
  test
```

If `xcode-select -p` points at the Command Line Tools, use the `DEVELOPER_DIR` prefix shown above. The Command Line Tools installation does not include the Swift Testing macro plugin.

## Project boundaries

- `RouteLensCore` must remain free of AppKit, SwiftUI, and UIKit imports.
- `RouteLensPresentation` must remain free of AppKit and SwiftUI imports.
- Keep Swift 6 strict-concurrency checking enabled.
- Do not add third-party runtime dependencies without prior discussion.
- Parser and decoder changes need fixture coverage. Regenerate fixtures with `swift Tools/generate-fixtures.swift` when the wire format changes.

## Generated project

`RouteLens.xcodeproj` is generated from `project.yml` and committed so the app opens directly. After changing `project.yml`, run `xcodegen generate` and commit the regenerated project with the source change.

## Commits and pull requests

- Use Conventional Commits, for example `fix(core): reject truncated route messages`.
- Add or update tests for behavior changes.
- Update `CHANGELOG.md` for user-visible changes.
- Describe what changed, why it changed, and how it was verified.
