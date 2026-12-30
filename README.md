# Marbles

Records a Google Meet (or any call), transcribes it on this Mac, tags speakers,
and places each screenshot in the transcript where it was taken.

Everything runs locally: no account, no subscription, and audio never leaves your Mac.

## Install

    git clone https://github.com/andresquast/marbles.git
    cd marbles
    bash build.sh

Needs macOS 15 or later on Apple silicon, and Xcode (or a Swift 6 toolchain).
`build.sh` installs `Marbles.app` in `/Applications`, adds it to your Dock
(restarting the Dock once), opens it and runs the tests. The first build and
first transcription download the library and speech models; after that no
network is needed.

macOS asks for microphone and screen and system audio recording access, plus
camera access for in-person sessions.

## Use

1. Wear headphones (cleanest separation between you and everyone else).
2. Tell the call you're recording, tick the box, press Start.
3. Press ⌃⌥S or the Screenshot button whenever something is worth keeping.
   A banner confirms it; a second press within 5 seconds is ignored.
   ⌃⌥R starts and stops recording. Change both in Settings (⌘,).
4. Press Stop. Then type real names over "Speaker 1", "Speaker 2".
5. The timeline under the title shows who spoke when; click it to jump there.
   Press ▶ on a line to hear it. The ⋯ menu edits the text or moves the line to
   another speaker. If the speaker count was wrong, change it and transcribe again.

Search finds words, names and titles across meetings. "Export…" saves one HTML
file with the screenshots inside it. The meeting name defaults to the Meet
window's title. A transcription interrupted by quitting resumes on next launch.

## Questions

Put a list in `~/Marbles Recordings/Question Lists/<name>.md`, one question per
line starting with "- ". Pick it under "Questions" (a new list is picked for
you), then click each question as you ask it.
You can also add and reword questions in the app. Before a meeting that changes
the list; during one it changes only that meeting. The transcript marks that moment,
and `transcript.md` groups what was said until the next marked question.

## Summaries

On the Summary tab, "Summarize" writes a summary, decisions, action items and open questions, using a
model that runs on this Mac. It needs [Ollama](https://ollama.com) and one model:

    ollama pull qwen3:8b

On the Decomp tab, "Decomp" breaks a working session into pain points, user stories with acceptance
criteria, open questions and action items. Each links to the line it came from.
Check them: a small local model can miss or misread things.

Ollama's cloud models are never used.

Past meetings are listed in the app. Each one is a folder in `~/Marbles Recordings`:
`transcript.html`, `transcript.md`, `screenshots/`, `session.json`, and the audio
(compressed after transcription, or deleted if you ticked that box).

## Capture scope

Video call: screenshots show only the window you pick. Audio comes from that
window's whole app, so other tabs in the same browser are heard. Use a browser
just for the meeting if that matters.

In person: choose "In person". The Mac's mic records the room, voices are
separated, and the screenshot button takes a camera photo (an iPhone works via
Continuity Camera).

## Limits

- Transcription runs after you press Stop, not live.
- English is the default. "Other" auto-detects the other languages of the
  Parakeet v3 model, mostly European ones, and downloads it on first use.
- Speakers are told apart by voice, so people sharing one room mic may merge.
- Don't use it where recording isn't allowed, including anything with patient
  information unless your employer has approved it.

## License

MIT. See [LICENSE](LICENSE). Transcription and speaker separation use
[FluidAudio](https://github.com/FluidInference/FluidAudio), which has its own
license, as do the models it downloads.
