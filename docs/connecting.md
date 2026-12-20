# Connect a game to Sinnoh Studio

For one bubble in any game, select its text on screen. To follow an entire conversation, use a game or helper that writes the current line to a small file on your Mac. The ferry scene lets you try this without a game.

## Read a bubble from an unmodified emulator

1. Add your OpenAI or Google Gemini key under **Settings → API keys**. Leave the game’s dialogue box visible beside Studio.
2. Choose **Your own line → Read screen area…**. If macOS asks, grant screen recording access. You may need to reopen Studio the first time.
3. Drag around the dialogue on one display. Press Escape or right-click to cancel. Keep the selection under 4 million pixels and 4 MB.
4. Check the preview. Choose **OpenAI** or **Google Gemini** under **Read with**. **Cancel** discards the image. **Send to** sends the image to that service once, which may incur a charge.
5. Check the text in **Original**. A successful reading replaces your draft, so correct any missing characters before you translate or practice.

Studio holds the selection in memory. It neither saves a screenshot to disk nor uses the clipboard. Each new bubble needs a fresh selection. The default services read images with `gpt-5-mini` or `gemini-3.1-flash-lite`. [OpenAI image input](https://developers.openai.com/api/docs/guides/images-vision) · [Gemini image input](https://ai.google.dev/api/generate-content)

## Try a scene without a game

1. Open Terminal in the downloaded project folder. Run the command below with Python 3.8 or later.

   ```sh
   python3 examples/feed.py --demo
   ```

2. In Studio, set the source language to **German**. Choose Swedish, Japanese, Korean, Swiss German (Zurich), or English to practice. The scene includes translations for all five, so you can use **Enter my own translation**, **Mac voices**, and **Type my answer** without signing up for a service.
3. Open **Live dialogue** and click **Choose file…**. Press Shift-Command-G, paste the path below, then press Return. Select the file and click **Follow**.

   ```text
   ~/Library/Application Support/Sinnoh Studio/Dialogue.json
   ```

4. Switch to **Play view** and look for “Warte! Hast du den Pfiff gehört?” The compact window puts your study language at the top and the German original at the bottom. When the file includes English, it appears in the middle. If you already use English as your source or study language, you see it once in that position.
5. Press Return in **Terminal** to advance one bubble. On the third line, compare the color of *die Karte* with *the map* and, in Swedish, *kartan*. The colors follow the meaning even when the word order changes. The scene ends after four lines. Click **Pause** in Studio when you're done.

To advance automatically every five seconds, run `python3 examples/feed.py --demo --interval 5`. For an English original, add `--demo-source en` and select English as Studio’s source language. The demo also accepts `de`, `gsw`, `sv`, `ja`, and `ko`.

The helper keeps the last line in the file so you can review it. To mark the bubble as closed, run `python3 examples/feed.py --clear`. To put the file somewhere else, add `--output "$HOME/Desktop/Practice.json"` to every command and choose that file in Studio.

## Connect your own game

If your version of FullDex already exports `GameDialogue.json`, open a dialogue box in the game, choose the matching source language, and click **Live dialogue → FullDex → Follow**. Studio reads this file directly.

```text
~/Library/Application Support/Sinnoh Reader/GameDialogue.json
```

The FullDex button works with versions that write this file. Studio uses the words in each active bubble and skips entries that contain only a reference to the game's script. If you changed the export location, use **Choose file…** and select the file for the current bubble.

If your game lets you copy dialogue, you can paste individual lines into Studio. For longer conversations, start the optional Mac clipboard helper in Terminal.

```sh
python3 examples/feed.py --watch-clipboard
```

Type `YES` to start. Choose the same file as in the ferry scene and click **Follow**. The helper ignores the text already on your clipboard. While it runs, it checks for changes every half second and writes new copied text **from any app** to the file. Copy only dialogue. Press **Control-C in Terminal** before copying a password or switching tasks. That stops the helper and clears the line from the file. Studio’s **Pause** button stops following the file while the helper keeps running.

For a private trial, use the three settings above. With an online translator, the service can receive each new line while Studio follows the file. An online voice service receives the text it reads aloud. If you use online speech recognition, the service receives your recording. Keep service keys in Studio’s settings. [Service setup and data use](providers.md)

## Send lines from another program

To try a single line, run the following command. The speaker label is separate from the words you practice. Use `--name` for each name the learner may skip.

```sh
python3 examples/feed.py --speaker Scout --name Pia --text "Pia, kannst du die Karte lesen?" \
  --translation "en=Pia, can you read the map?" --translation "sv=Pia, kan du läsa kartan?"
```

If your emulator or translation tool writes one complete line to a text log each time a bubble appears, follow that log in Terminal. Replace the example path with yours.

```sh
tail -n 0 -F "$HOME/Documents/dialogue.txt" | python3 examples/feed.py --stdin
```

The helper accepts one line at a time and treats a blank line as a closed bubble. A log full of timestamps or debug messages will turn those into practice material too. Choose a file that contains only dialogue. Press Control-C to stop.

A Python program can also import the writer from the project folder. Call `publish` once when a line appears. Leave enough time for the learner to read it before sending the next one.

```python
from examples.feed import DEFAULT, publish

def bubble_opened(text, speaker, names, in_battle):
    publish(DEFAULT, text, speaker=speaker, names=names, battle=in_battle)

def bubble_closed():
    publish(DEFAULT, "")
```

## Write the file yourself

The file contains one JSON object (i.e., a set of named values, e.g., the line below). Save it as UTF-8 (i.e., a text format that supports multiple scripts, e.g., Japanese and Korean).

```json
{
  "version": 1,
  "id": "crossing-7",
  "text": "Pia, kannst du die Karte lesen?",
  "speaker": "Scout",
  "names": ["Pia", "ピア"],
  "translations": {
    "en": "Pia, can you read the map?",
    "sv": "Pia, kan du läsa kartan?",
    "ja": "ピア、地図は読める？"
  },
  "phrases": {
    "de": ["Pia", "kannst du", "die Karte", "lesen"],
    "en": ["Pia", "can you", "the map", "read"],
    "sv": ["Pia", "kan du", "kartan", "läsa"],
    "ja": ["ピア", "", "地図は", "読める"]
  },
  "battle": false
}
```

- Set `version` to `1`. Give each new bubble a unique text `id` of up to 256 characters. Keep that ID while the bubble stays open. Two different bubbles can contain the same words.
- Put the visible line in `text` (up to 2,000 characters). Studio joins line breaks with spaces. The entire file may contain up to 65,536 bytes.
- `speaker`, `names`, and `battle` are optional. Use up to 80 characters for the speaker and each of up to 32 names. Set `battle` to `true` for lines learners can filter out during combat.
- You can include `translations` keyed by [language code](../Sources/Studio/StudioLanguages.swift), e.g., `ja` for Japanese or `gsw` for Swiss German. Studio uses a supplied translation for the selected language before contacting a translator. Include spellings such as `ピア` in `names` if they appear in the translation.
- To close a bubble, write `{"version":1,"active":false}`. Give the next bubble a fresh ID.

### Match phrases across languages

To add colors, include `phrases` for the original and each translation you want to mark. Use up to six slots per language and give each list the same length. Copy each phrase exactly as it appears in that line, including capitalization. The third slot in the example always means “the map,” even though *read* comes first in English. Leave an empty string (`""`) when a language skips part of the phrase, as Japanese does in the second slot. You can pass the same lists to the Python writer with `publish(..., phrases=phrases)`.

Write the completed file under a temporary name in the same folder, then replace the current file in one step. The [example writer](../examples/feed.py) uses `os.replace` for this. Studio reads the latest bubble, so a burst of updates can skip intermediate lines. Send one finished line per bubble and choose a short enough wait in Studio for the pace of your game.
