# Connect a game to Sinnoh Studio

## Play along with the teaser

Open **Game window** to put the game on the left and both lines on the right. Studio works beside your emulator (i.e., the app running your game, e.g., mGBA). Keep using that app to play and save. Studio never takes control of the game.

| Game | Game text | Translation | Speak | Where to look |
| --- | --- | --- | --- | --- |
| Black | Japanese | English | Japanese | Upper screen. Use **Top bubble** when the dialogue moves up. |
| SoulSilver | English | Korean | Korean | Bottom of the upper screen |
| White | Japanese | English | Japanese | Upper screen. **Top bubble** also works here. |
| Platinum | Japanese | English | Japanese | Bottom of the upper screen |
| FireRed | English | Italian | Italian | Bottom of the game window |
| Emerald | English | Spanish | Spanish | Bottom of the game window |
| Explorers of Sky | English | Spanish | Spanish | Lower screen. Choose **Answers** and drag around one response to practice it. |

1. Pick your game from the list. **Identify game…** can also check a local .nds or .gba file. It reads four letters or digits on your Mac to select the game. If your copy is in another language, change **On screen**, **Translation** and **Test me in**. To try the layout offline, click **Try a line** or **Enter a line…**.
2. Under **Keys**, add your own [service key](providers.md#connect-an-account). Choose Anthropic, Gemini or OpenAI under **Read with**. Studio uses one request for the words and translation.
3. Open a dialogue box in your game. Click **Choose window…** and allow screen recording if macOS asks. Select just the game window. Drag around the dialogue on the preview, especially if your window has borders, a toolbar or a custom screen layout. Use **Refresh preview** to check the selection.
4. **Read once** sends the current contents of the marked rectangle. **Follow** waits for each new line to settle before sending it. Keep the line open while Studio reads it. **Stop** ends capture and cancels pending work. Stop before showing private information in the same window. **Change setup** lets you move the rectangle. **Edit line…** lets you correct a misread word or translation.
5. Turn on **Read each line aloud** for both voices. Under **Settings → Practice**, pick the order, passing score and number of lines between tests. A value of one prompts you after every eligible line. Zero leaves practice up to you. Studio skips recognized battle prompts and pauses its own reader for a test. Pause the game separately if you need to.
6. Under **Voices & mic**, select **ElevenLabs** for **Check my speech** and turn on **Show words as I speak**. Your key needs speech recognition access. For spoken examples, choose a Mac voice or a voice service. With ElevenLabs playback, choose a voice for each named speaker, or set the narrator for unlabeled lines.
7. Click **Speak**, allow the microphone and read the highlighted language. Green words count toward your score. Try just the missing words on your next take. **Compare** plays the example and your last take. **Continue** resumes a paused reader and **Skip** lets you move on. Short answers may turn green all at once.

We checked the seven presets against the original game files and real dialogue frames, then tested translation with Anthropic and both voice playback and live recognition with ElevenLabs. The tests used a second, computer-generated voice as the learner. Your window layout, microphone, service access and connection can affect the result. The download includes no game files, saved games or prepared dialogue from the teaser.

### Other ways to connect

For occasional lines, select one area on screen. To follow a text file, use **Live dialogue**. For Platinum, Black and White, [find the official game pages by language](editions.md).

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

2. Set the source to **English** and choose **Japanese** or **Chinese (Simplified)** to practice. The scene also includes Traditional Chinese, German, Swiss German, Swedish and Korean. Choose **Enter my own translation**, **Mac voices** and **Type my answer** to practice offline.
3. Open **Live dialogue** and click **Choose file…**. Press Shift-Command-G, paste the path below, then press Return. Select the file and click **Follow**.

   ```text
   ~/Library/Application Support/Sinnoh Studio/Dialogue.json
   ```

4. Switch to **Play view**. Look for “Wait! Did you hear that whistle?” below the Japanese or Chinese line.
5. Press Return in **Terminal** to advance one line. On line three, look for *the map*. The matching phrase is 地図は in Japanese and 地图 in Chinese. Click either phrase to hear it. After the fourth line, click **Pause** in Studio.

To advance every five seconds, run `python3 examples/feed.py --demo --interval 5`. To start with a different language, add `--demo-source ja` for Japanese, `--demo-source zh-Hans` for Simplified Chinese or `--demo-source zh-Hant` for Traditional Chinese. You can also use `de`, `gsw`, `sv`, `ko` or `en`. Match the source language in Studio.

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

Type `YES` to start and choose the same file as in the ferry scene. Click **Follow**. The helper ignores the existing clipboard. It detects new copies from **any app**. Each time you copy a line, type `SEND` in Terminal to share it with Studio, or press Return to skip. If you copy something else before answering, the old approval expires. Studio can send approved lines to the services you selected.

The helper skips some text that looks like a password or service key. It can miss private text. Press **Control-C in Terminal** to stop it and clear the file. **Pause** in Studio stops following but leaves the helper running.

For a private trial, use the three settings above. With an online translator, the service can receive each new line while Studio follows the file. An online voice service receives the text it reads aloud. If you use online speech recognition, the service receives your recording. Keep service keys in Studio’s settings. [Service setup and data use](providers.md)

## Prepare the next line

First connect the current bubble as described above. **Choose file…** tells Studio what’s on the screen now. **Choose game or scenes…** gives Studio a place to look for what might happen next. The two files have different jobs.

1. Choose a translator under **Settings → Services**. Turn on **Prepare the next line early** in **Settings → Live dialogue**. If you want the voice ready too, turn on **Read each new translation aloud** and choose a voice service.
2. With **FullDex** selected, Studio can check the last game in FullDex’s local games folder when you click **Follow**. You can turn this off in Settings. To pick a different game or an existing scene list, click **Choose game or scenes…**. **Forget** removes your manual selection.
3. Click **Follow**. Watch for **Next line ready** or **Next line and voice ready**. The count goes up when the game actually shows a prepared translation. If the text differs, Studio uses the line the game sent. A prediction never advances the game.
4. If a scene branches, Studio checks the preceding dialogue. When the choices still disagree, it can use a continuation you’ve seen before. Otherwise it waits. Mark battles with `"battle": true` to stop prediction even when you choose to read battle lines.

Studio prepares at most one line ahead. The service can charge for guesses even if you take another path. Every request counts toward the session limit. Supplied translations skip prediction. See [what leaves your Mac](providers.md#what-leaves-your-mac).

### What each game needs for next-line prediction

This table covers predictions from local files. The seven **Game window** presets above read dialogue directly from the selected window.

| Game | What Studio can read | What we tested |
| --- | --- | --- |
| Platinum | The current FullDex bubble plus an existing Reader dialogue export for supported German or English editions. Studio checks the edition name, game information, file size and dates. | Live German Platinum and two offscreen replays. The older export can’t verify every byte of the game. |
| Diamond, Pearl, HeartGold, SoulSilver, Black, White, Black 2, White 2 | Game identification, named plain text inside a DS file where present, or your matching scene list. | Made-up files for prediction. We also checked identification with Black, White and SoulSilver game files. |
| Game Boy, Game Boy Color and Game Boy Advance | The title or game code for supported Pokémon editions from Red through Emerald, FireRed and LeafGreen. Supply a scene list. | Example scenes, plus identification from FireRed and Emerald files. |
| Other emulators | A scene list beside the game, or a list you select directly. You can also learn from repeated live dialogue alone. | Example files with several extensions. No direct reading of game data for these formats. |

To predict dialogue, Studio needs a file that supplies the visible line. Recognizing the title alone can’t tell Studio where you are. Many commercial games store dialogue in a custom format. Studio reads ordinary text, leaves protected files alone and never runs game code. For technical details see the [cartridge title field](https://gbdev.io/pandocs/The_Cartridge_Header.html), [Nintendo DS file layout](https://ndspy.readthedocs.io/en/latest/api/rom.html) and [FullDex project](https://github.com/mamesj/fulldex/tree/v1.9.1).

### Give Studio a conversation

For a game called `Ferry.nds`, put a file named `Ferry.dialogue.txt` in the same folder. Write one complete bubble per line. Leave a blank line between conversations. The words must match the live dialogue.

```text
Where did the boat go?
It left five minutes ago.

Is that our boat?
That’s a duck.
```

You can also choose a scene list directly. Save the example below as `Ferry.scenes.json`. A scene is a group of consecutive bubbles. Give branches separate groups and repeat the shared opening.

```json
{"version":1,"game":"Ferry.nds","scenes":[["Where did the boat go?","It left five minutes ago."],["Is that our boat?","That’s a duck."]]}
```

If you write the live dialogue yourself, send the same game name each time. Try these commands one at a time, waiting for the first line to appear before running the second.

```sh
python3 examples/feed.py --game Ferry.nds --text "Is that our boat?"
python3 examples/feed.py --game Ferry.nds --text "That’s a duck."
```

For a custom setup, the [game reader](../examples/index_game.py) can write a private scene list outside this project. Add `--watch` to check for changed files every two seconds. Click **Pause** and then **Follow** to pick up a changed list in Studio.

```sh
python3 examples/index_game.py "$HOME/Games/Ferry.nds" --output "$HOME/Documents/Ferry.private.json"
```

### How it did in Platinum

In a replay of 8,945 events from 29 sessions, 3,235 nonbattle lines had another event in the same session. Studio suggested the next line 1,429 times. **1,332 suggestions matched** the next event, or **93.2% of guesses**. It made no suggestion for the other 1,806 eligible lines or any of the 5,685 events marked as battles. This check ignored punctuation, capitalization and spacing and kept learned sequences across sessions. A live request needs the actual text to match before Studio reuses it. These results describe one player’s history.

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
- `game` is an optional game filename, such as `Ferry.nds`. Send it when switching games so Studio can keep their conversations separate.
- `speaker`, `names`, and `battle` are optional. Use up to 80 characters for the speaker and each of up to 32 names. Set `battle` to `true` for lines learners can filter out during combat.
- You can include `translations` keyed by [language code](../Sources/Studio/StudioLanguages.swift), e.g., `ja` for Japanese or `gsw` for Swiss German. Studio uses a supplied translation for the selected language before contacting a translator. Include spellings such as `ピア` in `names` if they appear in the translation.
- To close a bubble, write `{"version":1,"active":false}`. Give the next bubble a fresh ID.

### Match phrases across languages

To add colors, include `phrases` for the original and each translation you want to mark. Use up to six slots per language and give each list the same length. Copy each phrase exactly as it appears in that line, including capitalization. The third slot in the example always means “the map,” even though *read* comes first in English. Leave an empty string (`""`) when a language skips part of the phrase, as Japanese does in the second slot. You can pass the same lists to the Python writer with `publish(..., phrases=phrases)`.

Write the completed file under a temporary name in the same folder, then replace the current file in one step. The [example writer](../examples/feed.py) uses `os.replace` for this. Studio reads the latest bubble, so a burst of updates can skip intermediate lines. Send one finished line per bubble and choose a short enough wait in Studio for the pace of your game.
