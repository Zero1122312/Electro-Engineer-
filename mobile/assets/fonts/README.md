# Fonts

This app bundles the Noto Sans Arabic font family (SIL Open Font
License 1.1) for Arabic UI text and PDF export:

- `NotoSansArabic-Regular.ttf` (244,072 bytes,
  SHA-256 `504d7407d86875acf7d04dfaa0fd7524d0b8797723bc4aa18022f29db25b0b6e`)
- `NotoSansArabic-Bold.ttf` (252,940 bytes,
  SHA-256 `ded6fc7359ca36d15d7aab9ef0c066e21ce48b26a069994d6602fa2cb9a1b952`)
- `OFL-NotoSansArabic.txt` — the full OFL 1.1 license text with the
  Noto Project copyright notice. Keep it next to the `.ttf` files
  in every redistribution (OFL condition 2).

## Vendored in the repository (Phase 15A, 2026-12-05)

The `.ttf` binaries are stored in git with this folder, so local
builds and CI use the exact same bytes and no build step downloads
fonts from a moving upstream branch. Upstream source:
https://github.com/notofonts/arabic (hinted TTFs, Noto Sans Arabic
2.012 family).

To update the fonts deliberately:

1. Download the new hinted TTFs from the upstream repository.
2. Replace the two `.ttf` files and refresh `OFL-NotoSansArabic.txt`
   if the upstream license file changed.
3. Update the byte sizes and SHA-256 hashes above.
4. Run `flutter test` and rebuild; commit the fonts, license and
   this README together so the change is reviewable in one commit.
