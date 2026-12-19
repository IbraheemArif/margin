`MarginDisplay.ttf` is a modified, subset copy of Source Serif 4: light, optical sizes 24 to 60. It is released under
the SIL Open Font License 1.1 in `MarginDisplay-OFL.txt`, so it carries its own name.

It is the website's `margin-display.woff2`, unpacked because macOS registers TrueType and not WOFF2, and fixed at weight
300, the only one the app uses:

```sh
fonttools varLib.instancer -o MarginDisplay.ttf margin-display.woff2 wght=300
```

Its names were then changed to *Margin Display Light*, with the PostScript name `MarginDisplay-Light`.
