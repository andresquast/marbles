# Marbles design system

"Sea glass": a calm, light, native Mac tool. The content is the design.
Tokens and components live in `Sources/MeetScribe/Design.swift`.

## Principles
- **Say why.** A disabled control has a line under it saying what it needs.
- **One obvious next step.** At most one filled button on a screen.
- **Native first.** System controls and text styles; no custom button shapes.
- **Read first.** The words come first; names and screenshots sit beside them.
- **Little decoration.** No gradients, glows or ornamental icons. The only shadow lifts the sidebar.
- **Never color alone.** Speakers have a name beside their color; warnings carry an icon.
- **Recoverable.** Destructive actions ask first and go to the Trash.

## Color (`Theme`)
Light only, also when the Mac is in Dark mode. A sea-glass tinted window with white
cards. One teal accent (also "You"), red for recording, amber for warnings. Other
colors tell speakers apart.

## Layout
`Space` 4, 8, 12, 16, 24, 32. Cards have radius 14, pictures 8. Text is left-aligned.
The sidebar is a card floating on the window.

A meeting has tabs (Transcript, Summary, Decomp) and actions on top. Below is the
reading card: title and speaker timeline stay put, the chosen tab scrolls. The
transcript has a 64 pt time column, then speaker and words. A side column holds
speaker names and screenshots, and the transcript marks where each was taken. In a
narrow window the side column goes away and both sit in the transcript.

## Components
`.panel()`, `QuestionRows`, `CaptureBanner` (confirms a capture over the call), `SpeakerTimeline` (who spoke when, one row each, click to jump), `Dot`,
`Notice`, `Field`, `Stage`, `MeetingTypeSwitch`.

## Type and icons
System text styles; times use fixed-width digits. SF Symbols only, where they aid
recognition. The app icon (`icon.swift`) is a flat marble.
