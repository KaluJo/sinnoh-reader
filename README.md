# Sinnoh Studio

Practice Japanese, Mandarin or Korean as you play. Sinnoh Studio puts the line you’re learning above its English meaning. Click a phrase to hear it, hide the line, then try saying it back.

Start with a short story on your Mac. You can try it without a game, account, microphone or internet connection. When you’re ready, bring your own dialogue and pick any two of 26 language options.

## Seven games, seven speaking tests

The cake expired yesterday. How do you say “Get someone to try it first” in Spanish?

https://github.com/user-attachments/assets/9d4999b9-a4b1-488d-b8d1-d1395f3eb3d8

**Turn on sound** for the 59-second teaser. In this preview of the next Mac version, a sample voice answers in Japanese, Korean, Italian and Spanish. Watch the words turn green as Studio recognizes them.

## Keep the game in view

Click **Play view** or press **Shift-Command-P**. The reader fits along the right edge of your screen. You can move it, resize it or unpin it. Switch back to **Studio** whenever you need the full workspace.

A fox just ran off with your sandwich. On line three of **Trail story**, look for the teal phrase. Follow it from キツネが, 一只狐狸 or 여우가 to *a fox*. The words can change places and keep their color.

<p>
  <img src="docs/play-ja.png" width="31%" alt="Japanese above English. キツネが and a fox share the same teal background.">
  <img src="docs/play-zh-Hans.png" width="31%" alt="Mandarin above English. 一只狐狸 and a fox share the same teal background.">
  <img src="docs/play-ko.png" width="31%" alt="Korean above English. 여우가 and a fox share the same teal background.">
</p>

For Japanese dialogue with an English translation, the original line comes first in Play view. Other pairs start with your practice language. Use **Original line first** in the three-dot menu to set your preferred order across all pairs. When you use two languages other than English, an English meaning appears in the middle if available. Hide it in the three-dot menu. Use the arrows to review earlier lines, then click **Follow game** to catch up. Typing an answer or reviewing a line pauses the reader. Your game keeps running.

## Try the ferry scene

Can you read the map before the boat leaves? Watch Studio follow four English lines, then hide the last Japanese line for a recall test.

<img src="docs/ferry.gif" width="305" alt="The ferry scene advances one line at a time. Studio hides the Japanese shortcut through the orchard, then marks the typed answer correct.">

[Play the ferry scene](docs/connecting.md#try-a-scene-without-a-game) with the included translations. You can also start in Japanese or Chinese and practice English.

## Hear the next line sooner

In **Settings → Live dialogue**, turn on **Prepare the next line early**. Studio can learn a conversation as you replay it or look up the next line in a local scene list. You need an online translator to prepare translations. Turn on automatic playback to prepare the voice too. A wrong guess can still cost you a request. The feature starts off.

**Game coverage** · I tested this with German Platinum and an existing local dialogue export. Studio also recognizes Black, White and their sequels from game files. For those games you still need a source for the current bubble. For first-time predictions, supply readable scenes too. [See what works with each game and how to connect it](docs/connecting.md#prepare-the-next-line).

## Try it in a minute

You need a Mac running macOS 14 or later and Swift 5.10 or later. Apple’s Command Line Tools include Swift. If you need them, run `xcode-select --install` in Terminal and finish the installer first.

```sh
git clone https://github.com/KaluJo/sinnoh-reader.git
cd sinnoh-reader
./build.command
```

The script builds and opens **Sinnoh Studio.app** in the project’s hidden `.build` folder. To keep it in Applications, run `open .build` and drag the app there. You can also [download the source](https://github.com/KaluJo/sinnoh-reader/archive/refs/heads/main.zip), unpack it, open Terminal in that folder and run `zsh build.command`.

Start with **Trail story**. The fox, the missing sandwich and all six lines are included. Pick a language pair at the top, click **Listen**, then hide the practice line with the eye button. Type what you heard and click **Check**. You can do this with an installed Mac voice and no account.

![The trail story in Sinnoh Studio. A Japanese line about a fox with a sandwich appears above its English meaning, with controls for replay, slower speech and answering from memory.](docs/trail-story.png)

## Practice from a game

[Check the official Nintendo DS editions](docs/editions.md) for Platinum, Black and White in seven languages. You can also find the links in **Live dialogue → Nintendo DS editions**.

- **Paste a line.** Choose **Your own line** and enter the original and a translation. To have Studio translate for you, choose a service under **Settings → Services**. Add names to skip when scoring, separated by commas.
- **Read one bubble on screen.** Click **Read screen area…** and drag over the dialogue in an emulator. Review the image before sending it to OpenAI or Google Gemini. Correct the text if needed.
- **Follow a conversation.** Under **Live dialogue**, select a dialogue file and click **Follow**. A compatible FullDex build can supply the current Platinum bubble. Other games can use the included Python helper. Try the four-line ferry scene with `python3 examples/feed.py --demo`. [Connect a game or build your own integration](docs/connecting.md)
- **Practice out loud.** Choose a speech recognition service, click **Speak** and read the line. Click **Send** to check it. A 90% match passes by default. The score compares words or characters with a transcript, so it can miss differences in pronunciation or alternate spellings.

Play view can match phrases from translations your game supplies or from a translation service. Your service can return the translation, English meaning and matching phrases together. Longer replies can cost more. Turn matching off in **Settings → Services**. You can also skip battle dialogue and set how long a bubble must stay visible in **Settings → Live dialogue**.

Studio runs separately from your game. This download includes Studio, two original practice scenes and tools for reading dialogue you provide. It contains no games, game scripts, recordings, emulators or service accounts. Use only material you have permission to use and share.

This independent project has no affiliation with Nintendo, Game Freak or The Pokémon Company. Game titles identify compatible software. Their owners retain their trademarks and rights to the games. The [MIT license](LICENSE) covers Studio’s own code and documentation. It grants no rights to third-party games, voices or music. [What you can share](CONTRIBUTING.md)

## Make it yours

Pick any two of **26 language options**. Each has its own voice, volume, playback speed and text size. For example, set a slower pace for Japanese and keep English at normal speed. The two Chinese options use different writing systems. Swiss German uses Zürich dialect for text and German (Switzerland) for speech where available.

Arabic, Brazilian Portuguese, Chinese (Simplified or Traditional), Danish, Dutch, English, Finnish, French, German, Greek, Hindi, Indonesian, Italian, Japanese, Korean, Norwegian Bokmål, Polish, Russian, Spanish, Swedish, Swiss German (Zurich), Thai, Turkish, Ukrainian and Vietnamese.

**Settings → API keys** stores a provider key (i.e., a code that lets Studio use your account, e.g., an ElevenLabs key) in your Mac’s Keychain. Choose services independently for each task. You can use Gemini to translate, Azure to read aloud and Deepgram to check your answer. Voice and language coverage varies by service. [Connect your accounts and choose voices](docs/providers.md)

- **Translation** supports Anthropic, Google Gemini and OpenAI.
- **Read aloud** supports Mac voices, Azure Speech, ElevenLabs and OpenAI.
- **Speech recognition** supports Azure Speech, Deepgram, ElevenLabs and OpenAI.
- **Screen reading** supports Google Gemini and OpenAI.

## Privacy and costs

Studio starts with manual translation, Mac voices and typed practice. You decide when to follow a file or send a screen selection. Hosted services charge your own account according to your plan. Studio starts with a limit of 30 service requests per window session. Change it under **Settings → Live dialogue**. A request can cost different amounts depending on the service and the length of the line.

The optional clipboard helper asks before sharing each copy. Press Return to skip it. Studio looks for common passwords and service keys in text, but it can miss them. Review each selection before sending, especially images and audio. [Report a privacy issue privately](SECURITY.md).

Saved lines stay in your Mac’s preferences. Recent live lines and voice playback are kept in memory while the window is open. Studio deletes its temporary microphone file after reading or canceling it. Your speech service receives audio on **Send** or after 55 seconds of recording. Click **Cancel** before then to discard the take. [Details on the data each service receives](docs/providers.md#what-leaves-your-mac)

## Build on it

To run all the checks, install Python 3.8 or later alongside Apple’s developer tools. The app and examples use the libraries included with those tools.

```sh
./check.command
./build.command --build-only
```

The checks cover clipboard consent, the files selected for release, game identification, dialogue prediction, canceled requests, all 156 practice lines, live dialogue, saved settings, scoring, screen selection limits and all six service integrations with simulated replies. They run without a game, microphone or service key.

To add a language, start with [StudioLanguages.swift](Sources/Studio/StudioLanguages.swift). Supply its translations for the six story turns, language code, speech locale (i.e., the language and region used for audio, e.g., `ko-KR`) and default voice. For a new service, see [StudioProviders.swift](Sources/Studio/StudioProviders.swift) and [the offline service checks](Tests/ProviderChecks.swift). For a new game, you can start with [the dialogue writer](examples/feed.py) without changing the Mac app.

Contributions are welcome, especially improvements to the sample translations and connections to other games. Use a made-up sentence in bug reports and leave out personal keys, recordings, game files and saves.

[MIT license](LICENSE)
