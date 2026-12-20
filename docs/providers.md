# Choose your translation and voice services

Start with **Enter my own translation**, **Mac voices** and **Type my answer**. These choices work without a paid account. Try the included Japanese or Korean sample first to hear which voices your Mac has installed.

For live dialogue, choose a translation service. Add a voice service if you want different voices, or choose a transcription service to check what you say. You can mix them. For example, use Gemini to translate a German line into Japanese, a Mac voice to read it, and Deepgram to transcribe your answer.

## Connect an account

1. Create an API key (i.e., a private code that lets Studio use your account, e.g., an ElevenLabs key) from the provider’s link below. Create a separate key for Studio so you can turn it off independently.
2. Open **Settings → API keys**, select the service, paste your key and save. If you chose Azure, enter the region of your Speech resource as well.
3. Choose the service for the task you want. Leave the model field blank to use the default. A model name tells the service which version to run, such as `gpt-transcribe` for recorded answers.
4. Try one line before you enable automatic playback. Each provider sets its own fees. Studio’s request limit counts attempts during a session. Check your provider’s account for actual charges.

Studio checks the Mac login keychain first. If the key is missing, Studio can use a setting inherited from the program that launched it, such as `OPENAI_API_KEY` from a terminal. Removing a saved key leaves that setting in effect. For a Mac app opened in Finder, use **Settings → API keys**.

## Translation

To prepare **Play view**, Studio asks for the translation and up to six matching phrases in the same request, even if you start in the wider window. If neither language is English, the same request includes an English translation. Longer replies can cost more. Turn this off under **Settings → Services → Play view**. Battle lines skip phrase matching. A supplied translation can include phrases, so Studio can use it without calling a translation service.

Tap a highlighted phrase to hear it in that row’s language. A hosted voice receives the selected phrase. Replaying it can use the audio already in memory. If a service returns a phrase that appears twice or overlaps another selection, Studio shows the translation without those highlights.

- **Anthropic** uses `claude-haiku-5-5`. Create a key in your Claude Console workspace or supply `ANTHROPIC_API_KEY`. If your Claude plan includes monthly API credits, link the Console organization that owns your key to that plan. [Claude credits and billing](https://support.claude.com/en/articles/8977456-how-do-i-pay-for-my-claude-api-usage) [Claude Console keys](https://platform.claude.com/settings/keys) · [Messages](https://platform.claude.com/docs/en/api/messages/create) · [Model names](https://platform.claude.com/docs/en/models/overview) · [API versions](https://platform.claude.com/docs/en/api/versioning)
- **Google Gemini** uses `gemini-3.1-flash-lite`. Create a key for a project in Google AI Studio or supply `GEMINI_API_KEY`. If you choose another model, enter just its name, without a `models/` prefix. [Google AI Studio keys](https://aistudio.google.com/apikey) · [Key setup](https://ai.google.dev/gemini-api/docs/api-key) · [Text generation](https://ai.google.dev/api/generate-content) · [Models](https://ai.google.dev/gemini-api/docs/models)
- **OpenAI** uses `gpt-5-mini` for translation. Create a key in your OpenAI project or supply `OPENAI_API_KEY`. You can use that key for any of the three tasks if your project grants access to the relevant models. [OpenAI keys](https://platform.openai.com/api-keys) · [Text generation](https://developers.openai.com/api/docs/guides/text) · [GPT-5 mini](https://developers.openai.com/api/docs/models/gpt-5-mini)

## Playback and speaking practice

### Azure Speech

In the Azure portal, open your Speech resource and copy a key and its region. Enter the short region name, such as `switzerlandnorth`, in Settings. The optional launch setting is `AZURE_SPEECH_KEY`. Studio uses Azure’s public regional addresses. [Azure portal](https://portal.azure.com/) · [Speech setup](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/get-started-text-to-speech) · [Regions](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/regions)

Studio picks a voice for each language. You can change the voice by entering a name from Microsoft’s list, such as `ja-JP-NanamiNeural`, `ko-KR-SunHiNeural` or `de-CH-JanNeural`. For Zurich dialect practice, Studio requests a Swiss German translation and uses German (Switzerland) for speech. Expect differences between the dialect you say and the spelling you see in a transcript. Azure supplies several versions of what it heard. Studio prefers words for “drei Tage” and digits for “3 Tage.” [Language and voice list](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/language-support) · [Playback](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech) · [Short recordings](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-speech-to-text-short)

### ElevenLabs

For playback, Studio requests [speech with timing](https://elevenlabs.io/docs/api-reference/text-to-speech/convert-with-timestamps). The yellow highlight follows the supplied timings, including when you change the playback speed. Mac voices use the word ranges macOS reports. When a service supplies no usable timing, Studio estimates the position from the length of the recording.

For word-by-word feedback, select ElevenLabs under **Check my speech** and enable live feedback. **Speak** sends microphone audio immediately. **Finish** requests a final transcript. **Cancel** stops the stream, and the service keeps any audio it already received according to your account settings. Studio uses [Scribe Realtime](https://elevenlabs.io/docs/api-reference/speech-to-text/v-1-speech-to-text-realtime) for live feedback and counts each listening session as one request. The model field for completed recordings applies only when live feedback is off.

On a Mac with Sinnoh Reader, you can choose to use its saved ElevenLabs key from Studio. Studio reads it when needed and keeps no second copy in Keychain. A key saved directly in Studio takes priority.

Give the key access to the tasks you select, such as text to speech or speech to text. Use the key in Settings or supply `ELEVENLABS_API_KEY`. In **My Voices**, open the three-dot menu and choose **Copy voice ID** to get the code for a voice. A blank voice field uses `JBFqnCBsd6RMkjVDRZzb`, the example from ElevenLabs. If your account cannot use that voice, select one you have access to. [ElevenLabs keys](https://elevenlabs.io/app/developers/api-keys) · [Key permissions](https://elevenlabs.io/docs/api-reference/authentication) · [Find a voice ID](https://elevenlabs.io/docs/help-center/technical/how-do-i-find-the-voice-id-of-my-voices-via-the-website-and-api)

Studio uses `eleven_flash_v2_5` for playback and `eleven_v3` for Thai. You can also try `eleven_multilingual_v2` for Japanese or Korean. That version infers the language from the text. Recorded answers use `scribe_v3`. If the line includes a digit, Studio asks Scribe to write numbers as digits. Otherwise, it asks for words. This choice applies to the entire recording. ElevenLabs gets the German language hint (`de`) for Swiss German and the Chinese hint (`zh`) for Traditional Chinese (`zh-TW`). [Models and languages](https://elevenlabs.io/docs/overview/models) · [Playback](https://elevenlabs.io/docs/api-reference/text-to-speech/convert) · [Transcription](https://elevenlabs.io/docs/api-reference/speech-to-text/convert)

### OpenAI

Studio asks `gpt-audio-1.5` to read one line verbatim using the `alloy` voice. It checks the transcript supplied with the audio before playback. If that transcript changes the wording, Studio skips the audio. Even a number written out as words can trigger this check. Try a Mac voice for that line. The voice is AI-generated. [Audio in Chat Completions](https://developers.openai.com/api/docs/guides/audio-chat-completions) · [Audio model](https://developers.openai.com/api/docs/models/gpt-audio-1.5)

Studio sends recorded answers to `gpt-transcribe`. For Swiss German, Studio gives OpenAI the German language hint (`de`). For replacement models, choose one that accepts recorded files. OpenAI lists retirement dates for older voice and transcription models. [File transcription](https://developers.openai.com/api/docs/guides/speech-to-text) · [Retirement dates](https://developers.openai.com/api/docs/deprecations)

### Deepgram

Create a project key with permission to transcribe audio or supply `DEEPGRAM_API_KEY`. Studio uses `nova-3` for recorded answers and passes the selected language, including `de-CH` for German (Switzerland). [Deepgram Console](https://console.deepgram.com/) · [Create a key](https://developers.deepgram.com/docs/create-additional-api-keys) · [Recorded audio](https://developers.deepgram.com/reference/speech-to-text/listen-pre-recorded) · [Languages](https://developers.deepgram.com/docs/models-languages-overview)

## What leaves your Mac

**Game window** previews one window locally. **Read once** sends a picture of the selected rectangle to Anthropic, Gemini or OpenAI for reading and translation. **Follow** repeats this for changing content, including anything else you display in that rectangle. The image reader can mistake a menu for dialogue. Clicking **Stop** ends capture. It can’t recall an image already sent. The game file stays on your Mac.

When you choose **Read screen area…**, Studio shows a preview. Clicking **Send to** sends that selection to OpenAI or Gemini for a single request. Read the result before you translate it. [Choose the dialogue area](connecting.md#read-a-bubble-from-an-unmodified-emulator)

**Prepare the next line early** starts off. With it on, the translator may receive one likely next line before it appears. When phrase colors are on, the previous line can go along to clarify the meaning. Automatic playback with an online voice can send the predicted translation to your speech service. Even unused requests count. **Pause** cancels pending work, but your provider may already have received it.

Studio reads the selected game or scene list on this Mac. It sends only dialogue for these requests. It keeps the path to the selected file until you click **Forget**. A successful key lookup lasts for the open Studio window. Replacing or removing a key in Studio updates it immediately. If you change one in Keychain Access, close and reopen the window.

Your translation service receives the dialogue and language instructions. A hosted voice receives the text you play. Your transcription service receives your recorded clip and a language hint. Studio sends each request directly to the selected service. That service’s retention and billing settings apply. OpenAI text and voice requests set `store` to `false`. Other retention rules can still apply, including rules for abuse monitoring. [OpenAI data controls](https://developers.openai.com/api/docs/guides/your-data)

Keep keys out of game files, screenshots and project files. If a key leaks, revoke it in the provider’s account and save a replacement in Studio.

## If a service declines a request

- Check that the key belongs to the service you chose. For Azure, also check that the key and region belong to the same resource.
- Clear any custom model and voice names, then retry a short line. A voice can be available for one account or language and missing for another.
- If you reach a request limit, check Studio’s session count and your provider’s balance. Canceling a request after it leaves your Mac can still incur a charge.

The [offline checks](../Tests/ProviderChecks.swift) use sample replies to exercise all six services. They can run without a key. Your first live request checks your own account’s access to the selected model.
