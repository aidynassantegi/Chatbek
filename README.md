# Chatbek

**English** · [Русский](README.ru.md)

A native macOS app for AI chats: a full main window like the ChatGPT and Claude desktop apps, plus a mini window that floats above everything on a global hotkey. Use any model — Claude Code with your subscription, Anthropic, OpenAI, Gemini, OpenRouter, local Ollama or any OpenAI-compatible server. Every chat is a plain folder with a Markdown transcript.

## Features

- **Main window** — chat list with search on the left, conversation on the right. The green button or ⌃⌘F switches to macOS full screen.
- **Mini window** — opens with a global hotkey (⌥Space by default) from any app. It floats above all windows and Spaces, doesn't bring the main window forward and doesn't steal focus from the app you're working in. It starts as a single message field and grows with the answer.
- **Both windows, one chat** — open the same chat in both and the answer streams in both.
- **Any model** — Claude Code (your Claude subscription), Anthropic API, OpenAI, Google Gemini, OpenRouter, Ollama or a custom OpenAI-compatible server (LM Studio, Groq, DeepSeek, Mistral…). Pick a model from the message field; every chat remembers its own.
- **Chats are folders** — `~/Chatbek/<topic>/chat.md`. After the first answer the model names the chat, and the folder is renamed.
- **Rich Markdown** — headings, tables, quotes, task lists, nested lists, strikethrough and code blocks with syntax highlighting.
- **Text actions** — select text in any app, press a shortcut, and the model rewrites or translates it in place using your own prompt.
- **Local voice input** — speech recognition on your Mac with [whisper.cpp](https://github.com/ggml-org/whisper.cpp), like Handy. Your own vocabulary and corrections.
- **Hide from screen sharing** — keep the windows out of screenshots, recordings and calls.
- **Native look** — calm muted colors on frosted glass, light and dark themes, a typeface drawn for Cyrillic, settings inside the main window, English and Russian interface.

```
~/Chatbek/
├── nginx setup/
│   ├── chat.md        ← the whole conversation
│   └── .session       ← Claude Code session id
└── plov recipe/
    └── chat.md
```

## Requirements

- macOS 13.3 or later
- Xcode or the Command Line Tools to build (`xcode-select --install`)
- At least one model provider — see [Models](#models)

## Build

```bash
git clone https://github.com/aidynassantegi/Chatbek.git
cd Chatbek
./build.sh
cp -R build/Chatbek.app /Applications/
open /Applications/Chatbek.app
```

The first build downloads whisper.cpp (pinned by checksum in `Package.swift`). The app itself is about 16 MB; speech models are downloaded separately in Settings.

## Keyboard shortcuts

| Shortcut | Action |
|---|---|
| Enter / Shift+Enter | send / new line |
| ⌘N | new chat (works while an answer is still streaming) |
| ⌃⌘F | main window: full screen on/off; mini window: open the chat in the main window |
| ⌘D or 🎤 | voice input: start recording, press again to transcribe (Esc cancels) |
| ⌃C or ■ | stop the answer |
| Esc | hide the mini window |
| ⌘W | close the window (Chatbek stays in the Dock and menu bar) |
| ⌘O | show the chat folder in Finder |
| ⌘, | settings |

Commands in the message field: `/new`, `/chats`, `/open N`, `/folder`, `/help`.

## Models

Connect providers in **Settings → Models**. The model list comes from the provider itself, so new models appear automatically.

| Provider | What you need |
|---|---|
| Claude Code | [Claude Code](https://claude.com/claude-code) installed and signed in; uses your Claude subscription |
| Anthropic API, OpenAI, Gemini, OpenRouter | an API key from the provider, billed at its rates |
| Ollama | [Ollama](https://ollama.com) running with downloaded models; free and offline |
| Custom server | the URL of an OpenAI-compatible API and a key if needed |

API keys are stored in the macOS Keychain. Requests go straight from your Mac to the provider.
For recent Claude models over the API, Anthropic's server-side fallback (`fallbacks: "default"`) is enabled: if a model declines a request, Anthropic retries it on a suitable model.

## Voice input

Enable it in **Settings → Voice** and download a model there — nothing is bundled with the app.

| Model | Size | Notes |
|---|---|---|
| Base | 148 MB | fast, fine for short phrases |
| Small | 488 MB | balanced |
| Large v3 Turbo | 574 MB | quantized; best with mixed Russian and English (recommended) |
| Large v3 Turbo Full | 1.6 GB | the same model in full precision; slightly better on hard audio |

- **Language**: Auto picks only between Russian and English, or force one of them.
- **Your words**: names, terms and English words — recognition expects them and spells them your way.
- **Corrections**: `as recognized → correct` rules, applied to whole words only.

Models live in `~/Library/Application Support/Chatbek/Models`.

## Text actions

Select text in Telegram, a browser or any other app and press a shortcut: Chatbek replaces it with the model's version. ⌘Z brings the original back.

| Shortcut | Action |
|---|---|
| ⌃⌥R | rephrase: fix mistakes, remove filler words |
| ⌃⌥E | translate to English |

Change these prompts and shortcuts or add your own in **Settings → Actions**. Press the shortcut again to cancel. If you switch to another window or change the selection while the model is working, nothing is replaced and the result goes to the clipboard.

macOS asks for **Accessibility** access, because Chatbek presses ⌘C and ⌘V for you. Your clipboard is restored afterwards. After an update macOS may ask to grant this access again.

## Privacy

Chats are local Markdown files, keys are in the Keychain, and speech is recognized on your Mac. Chatbek sends your messages, and the text you select for an action, only to the model provider you choose. Deleted chats go to the macOS Trash.

## Contributing

Issues and pull requests are welcome. The app is plain AppKit with no dependencies besides whisper.cpp.

## License

[MIT](LICENSE). Bundled: [Golos Text](https://github.com/googlefonts/golos-text) (OFL 1.1) and [Lucide](https://lucide.dev) icons (ISC); their licenses are in `Resources/Licenses`.

Chatbek is an independent project and is not affiliated with Anthropic, OpenAI, Google or any other model provider.
