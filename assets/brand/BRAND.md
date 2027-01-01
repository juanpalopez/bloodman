# Bloodman brand

A drop of blood with a container cut out of it, and an arrow on the container's edge. Juan Pablo made the logo with Gemini and chose it on 1 January 2027. These files are a vector redraw of it.

| Colour | Hex | Use |
|---|---|---|
| Red | `#D71C2A` | Lit side of the drop |
| Shade | `#7A0C19` | Dark side of the drop, on light grounds |
| Shade on dark | `#9E1627` | Dark side of the drop, on dark grounds |
| Ink | `#1B1A1E` | Name and text |
| White, Night | `#FFFFFF`, `#0E0A0C` | Grounds |

- The name is lowercase in the logo, and "Bloodman" in a sentence.
- Text beside the logo: Outfit, weight 500 (open-licensed, Google Fonts). The SVGs are outlined and do not need it.
- At 48px and below use the favicon files, which leave out the arrow and have wider gaps.

| File | Use |
|---|---|
| `readme-banner-light`, `readme-banner-dark` (`.svg`, `.png`) | Top of the README, 1600x480, one for each GitHub theme |
| `social-preview.png`, `.svg` | GitHub social preview, 1280x640 |
| `logo-on-light.svg`, `logo-on-dark.svg` | The full logo, name below |
| `lockup-on-light.svg`, `lockup-on-dark.svg` | Name beside the mark |
| `mark-on-light.svg`, `mark-on-dark.svg`, `mark-mono.svg` | Mark alone |
| `icon.svg`, `icon-1024.png`, `icon-180.png` | App icon, profile picture |
| `favicon.svg`, `favicon-16.svg`, `favicon.ico` | Small sizes |

README markup:

    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="assets/brand/readme-banner-dark.svg">
      <img src="assets/brand/readme-banner-light.svg" alt="bloodman: containers and agent sandboxes, written in Blood" width="100%">
    </picture>
