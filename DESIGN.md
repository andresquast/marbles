# Marbles design system

Paper, ink and glass marbles. A native Mac app with system controls, warmed up.
Tokens and components live in `Sources/MeetScribe/Design.swift`.

## Principles
- **Say why.** A disabled control has a line under it saying what it needs.
- **One obvious next step.** One filled button per screen; everything else is tinted or tucked away.
- **One thing per screen.** Start, record, or read. The sidebar is only for moving between them.
- **Never color alone.** Speakers have a name beside their color; warnings carry an icon.
- **Recoverable.** Destructive actions ask first and go to the Trash.

## Color (light / dark in `Theme`)
Paper background, white or ink-blue cards. Cobalt is the accent and always "You";
cherry is recording; amber, teal, violet, moss and rose are other speakers.

## Spacing (4 pt scale)
`Space` xs 4, s 8, m 12, l 16, xl 24 (card padding), xxl 32 (page margin).

## Shape
Cards 18, images 12, buttons are capsules. One hairline (`Theme.edge`). Never a card inside a card.

## Components
`Marble`, `PillButton`, `Chip`, `.card()`, `Notice`, `Field`, `Stage`, `MeetingTypeSwitch`.

## Type and icons
System text styles; titles and buttons rounded; times use fixed-width digits
(the live timer is the one fixed size). SF Symbols only, named in `Icon`.
The app icon (`icon.swift`) is a glass marble.
