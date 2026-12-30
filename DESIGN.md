# Marbles design system

A quiet, dense, native Mac tool. The content is the design.
Tokens and components live in `Sources/MeetScribe/Design.swift`.

## Principles
- **Say why.** A disabled control has a line under it saying what it needs.
- **One obvious next step.** At most one filled button on a screen.
- **Native first.** System controls and text styles; no custom button shapes.
- **No decoration.** No gradients, glows, shadows or ornamental icons.
- **Never color alone.** Speakers have a name beside their color; warnings carry an icon.
- **Recoverable.** Destructive actions ask first and go to the Trash.

## Color (light / dark in `Theme`)
Neutral canvas, panel and hairline. One blue accent (also "You"), red for recording,
amber for warnings. Muted colors tell other speakers apart.

## Layout
`Space` 4, 8, 12, 16, 24, 32. Radius 6. Text is left-aligned. The transcript has a
64 pt time column, then speaker and words. Sections are divided by rules, not boxes.

## Components
`.panel()`, `Dot`, `Notice`, `Field`, `Stage`, `MeetingTypeSwitch`.

## Type and icons
System text styles; times use fixed-width digits. SF Symbols only, where they aid
recognition. The app icon (`icon.swift`) is a flat marble.
