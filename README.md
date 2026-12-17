<div align="center">
  <a href="https://github.com/PStarH/CoDraft" target="_blank"><img src="Resources/app.icon/Assets/43.png" width="138" /></a>
  <h1>CoDraft / 共稿</h1>
  <p><b>A native Mac app for local Markdown notes</b></p>
  <p>English · <a href="README_CN.md">中文</a> · <a href="README_TW.md">繁體</a> · <a href="README_JA.md">日本語</a> · <a href="README_KR.md">한국어</a> · <a href="README_DE.md">Deutsch</a> · <a href="README_FR.md">Français</a></p>
  <img alt="macOS 12.0+" src="https://img.shields.io/badge/macOS-12.0%2B-orange?style=flat-square">
</div>

> **Derivative work / 二创声明**: CoDraft is a fork and renamed derivative of [tw93/MiaoYan](https://github.com/tw93/MiaoYan), maintained by [PStarH](https://github.com/PStarH). The original work is © 2022 Tw93 and licensed under MIT. This fork preserves the original copyright notice and MIT license (see [LICENSE](LICENSE)); subsequent changes are the work of the CoDraft maintainers. CoDraft keeps compatibility with MiaoYan's bundle ID, `miaoyan://` URL scheme, iCloud container, and legacy data keys so existing notes and settings keep working. This is an independent fork and is not affiliated with or endorsed by the original author.

<img src="https://miaoyan.app/assets/shots/readme-en.webp?v=20261106" width="900" alt="CoDraft on Mac, iPad and iPhone" />

## Features

- **Local-first**: Notes are Markdown files in a folder you choose, with no data collection, and iCloud Drive or Nutstore can sync them across devices
- **Focused**: Folders, notes, and editor in three columns, with dark mode and no plugin system to maintain
- **Native**: Built with Swift 6, lighter than web wrappers, with 60fps scroll sync in split preview
- **Capable**: Wikilinks, LaTeX, Mermaid, version history, auto-formatting, and PPT presentations built in
- **Portable**: The iPhone and iPad apps are on the [App Store](https://apps.apple.com/app/miaoyan/id6759252269), one purchase covers them and the Mac, and they open the same iCloud Drive folder, so you can keep writing on your phone and tablet, share a note as an image, or start one from a widget, Siri or Shortcuts

## Installation

Get it on the App Store, one purchase for iPhone, iPad and Mac, with automatic updates:

<a href="https://apps.apple.com/app/miaoyan/id6759252269"><img src="https://cdn.tw93.fun/uPic/C3Renh.png" width="160" alt="Download on the Mac App Store" /></a>

The open-source Mac app is also available through Homebrew (`brew install --cask miaoyan`) or [GitHub Releases](https://github.com/tw93/MiaoYan/releases/latest) (macOS 12.0+).

## Sync with Nutstore or Other Cloud Drives

CoDraft does not sign in to WebDAV or cloud-drive accounts and only reads and writes the Markdown folder you choose. After installing, create a `CoDraft` folder in iCloud Drive, the local folder synced by the Nutstore desktop client, or any other location, then open Settings (⌘,) and set it as the storage path. iCloud Drive, Nutstore, Dropbox, or another cloud-drive client handles cross-device sync.

- **iPhone**: Pick the same cloud-drive folder in the system Files app, and if a provider does not offer a writable folder there, use iCloud Drive or make the folder available offline in that provider app first
- **Folder check**: CoDraft verifies read and write access before switching folders and keeps the current storage path if the folder is unavailable, without reporting the problem as a CoDraft sync failure

## CLI

```bash
# Install
curl -fsSL https://raw.githubusercontent.com/tw93/MiaoYan/main/scripts/install.sh | bash

# Usage
miao open <title|path>    # Open note or folder
miao new <title> [text]   # Create new note
miao search <query>       # Search notes in terminal
miao list [folder]        # List top-level folders, or the Markdown files in a folder
miao cat <title|path>     # Print note content
miao update               # Update CLI
```

## Split Editor & Preview Mode

Edit and preview sit side by side. Press `⌘\` to toggle split mode, or open Settings, go to Editor, and set Default Mode to Split. Why not WYSIWYG like Typora? Pure Markdown editing is the whole point. Native WYSIWYG in Swift is heavy and fragile; split mode keeps writing focused while giving you instant, synchronized visual feedback.

<img src="https://miaoyan.app/assets/shots/en-split-2400.webp" width="100%" alt="Split Editor & Preview Mode" />

## Documentation

- [Introduction to CoDraft](Resources/Initial/Introduction%20to%20MiaoYan.md) - Usage guide and keyboard shortcuts
- [Markdown Syntax Guide](Resources/Initial/CoDraft%20Markdown%20Syntax%20Guide.md) - Syntax reference with math and diagrams
- [PPT Presentation Mode](Resources/Initial/CoDraft%20PPT.md) - Guide to creating presentations with `---` slide separators
- [CoDraft Agent Skill](skills/miaoyan) - Teach your agent CoDraft syntax, attachments, PPT patterns, and CLI workflows
- [CoDraft Markdown Viewer (Chrome Extension)](https://chromewebstore.google.com/detail/miaoyan-markdown-viewer-r/jfbhohfabjdpiinkigocnlgkhaopnaee) - Offline Chrome extension for local `.md` files and raw Markdown URLs, plus [free online Markdown tools](https://miaoyan.app/tools/)

Install the official skill with `npx skills add tw93/MiaoYan/skills/miaoyan -g`, or in Claude Code with `/plugin install miaoyan --marketplace tw93/MiaoYan`.

## Support

- The most direct way to support me is getting [Mole for Mac](https://mole.fit), my paid Mac cleanup app
- If CoDraft helped you, give it a star, [share it](https://x.com/intent/tweet?url=https://github.com/tw93/MiaoYan&text=CoDraft%20-%20A%20native%20Mac%20app%20for%20local%20Markdown%20notes), or open an issue or PR
- I have two cats, TangYuan and Coke. If CoDraft brings you joy, you can feed them <a href="https://cats.tw93.fun?name=CoDraft" target="_blank">canned food 🥩</a>

These lovely people already did 🐱

<a href="https://cats.tw93.fun?name=CoDraft"><img src="https://raw.githubusercontent.com/tw93/sponsors/main/assets/sponsors.svg" width="1000" loading="lazy" /></a>

## Acknowledgments

- [glushchenko/fsnotes](https://github.com/glushchenko/fsnotes) - Initial project structure reference
- [stackotter/swift-cmark-gfm](https://github.com/stackotter/swift-cmark-gfm) - Swift Markdown parser
- [simonbs/Prettier](https://github.com/simonbs/Prettier) - Markdown formatting utilities
- [raspu/Highlightr](https://github.com/raspu/Highlightr) - Syntax highlighting
- [hakimel/reveal.js](https://github.com/hakimel/reveal.js) - PPT presentation framework

## License

MIT License
