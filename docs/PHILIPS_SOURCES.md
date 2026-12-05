# Philips / Signify luminaire catalog — sources and verification notes

Phase 16 research deliverable for Electro Engineer. All sources retrieved **2026-12-05**
from Signify's public product pages and datasheets (lighting.philips.com / signify.com).
No value in `philips_models.json` is estimated: every number below was read from a
retrieved Signify document, and any field not published there is `null` in the JSON.

## Conventions used

- **Efficacy** = lumens ÷ watts, computed (1 decimal). Where Signify's "rated" efficacy
  differs by rounding (e.g. panel 140 rated vs 138.5 computed), the computed value is used.
- **CRI**: datasheet ">80" recorded as `80`, ">90" as `90`, "CRI70/CRI80" as published.
- **Beam**: `beam_deg` is the *luminaire light beam spread* (not the LED source angle).
  For asymmetric spreads (e.g. 30° × 80°) `beam_deg` holds the larger plane and
  `beam_spread_note` records the full published spread.
- **Round luminaires**: length = width = overall diameter; height = overall height.
- **SHRmax**: checked in every retrieved datasheet — Signify does not publish SHRmax for
  any of these models, so `shr_max` is `null` throughout.
- **Photometry**: manufacturer IES files were downloaded from Signify's public photometric
  API (`api.microservices.signify.com/api/configurator/v2/getPhotometricAssets/ies?id=<12NC>&locale=en_AA`)
  and accepted only after the file header (`[LUMCAT]` = the model's 12NC, or `[LUMINAIRE]`
  = the exact product name for trunking/Luma family files) matched the model. The measured
  flux in each file also matches the rated lumens (see table).

## Models (18)

| # | Model (12NC) | Category | lm / W (lm/W) | CCT | CRI | Beam | UGR | IP | L×W×H mm | Photometry | Source |
|---|---|---|---|---|---|---|---|---|---|---|---|
| 1 | DN142B 20S/840 PSU-E UGR19 (911401552432) | downlight | 2350 / 19.2 (122.4) | 4000 | >80 | 60° | 19 | IP20 | 216×216×105 | IES ✓ (2301.9 lm in file) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401552432_EU.en_AA.PROF.FP/DN142B_20S_840_PSU_E_UGR19.pdf) |
| 2 | DN140B LED10S/830 PSU C IP54 PI6 (911401633405) | downlight | 1000 / 9.5 (105.3) | 3000 | >80 | 60° | 22 | IP20/54 | 162×162×82 | analytic 60° | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401633405_EU.en_AA.PROF.FP/Localized_commercial_leaflet_911401633405_en_AA.pdf) |
| 3 | DN572B LED24S/830UE PSU-E C WH (910505100951) | downlight | 2400 / 10.8 (222.2) | 3000 | >80 | 80° | 19 | IP20 | 214×214×119 | analytic 80° | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/910505100951_EU.en_AA.PROF.FP/Localized_commercial_leaflet_910505100951_en_AA.pdf) |
| 4 | RC132V G6 36S/840 PSU W60L60 OC (911401890585) | panel | 3600 / 26 (138.5) | 4000 | >80 | 90° | 19 | IP20/44 | 595×595×61 | IES ✓ (3609 lm) | [product page](https://www.lighting.philips.com/content/signify-multibrand/aa/en/product/product-detail-page.911401890585_EU.html) |
| 5 | RC132V G6 36S/840 WIA W30L120 OC (911401802887) | panel | 3600 / 26 (138.5) | 4000 | >80 | 90° | 19 | IP20/44 | 1195×295×70 | IES ✓ (3609 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401802887_EU.en_AA.PROF.FP/Localized_commercial_leaflet_911401802887_en_AA.pdf) |
| 6 | RC132V G6 36S/840 PSU W60L60 NOC IP65_20 (911401891585) | panel | 3600 / 26 (138.5) | 4000 | >80 | 120° | 22 | IP20/65 | 595×595×65 | IES ✓ (3600.2 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401891585_EU.en_AA.PROF.FP/Localized_commercial_leaflet_911401891585_en_AA.pdf) |
| 7 | BN126C LED41S/840 PSD L1200 (910505103402) | batten | 4100 / 34 (120.6) | 4000 | >80 | 120° | 26 | IP20 | 1135×65×65 | IES ✓ (4100.7 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/910505103402_EU.en_AA.PROF.FP/BN126C_LED41S_840_PSD_L1200.pdf) |
| 8 | BN126C LED64S/830_40 PSD L1200 (911401850287) | batten | 6400 / 45.5 (140.7) | 3000/4000 | >80 | 120° | 25 | IP20/40 | 1135×65×65 | IES ✓ (6401 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401850287_EU.en_AA.PROF.FP/BN126C_LED64S_830_40_PSD_L1200.pdf) |
| 9 | LL241X 53S/840 PSU NE WB 5x1.5 WH (910925870120) | batten (trunking) | 5300 / 34 (155.9) | 4000 | >80 | 84°×84° | 22 | IP20 | 1130×80×50 | IES ✓ (5303.6 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/910925870120_EU.en_AA.PROF.FP/Localized_commercial_leaflet_910925870120_en_AA.pdf) |
| 10 | LL243X 160S/840 UE DIA NB 7x1.5 WH (910925870138) | batten (trunking) | 16000 / 80 (200.0) | 4000 | >80 | NB (numeric unpublished) | 19 | IP20 | 3400×80×50 | IES ✓ (16033.9 lm) | [product page](https://www.signify.com/en-ae/prof/indoor-luminaires/trunking/basic-light-line-system/philips-coreline-trunking-gen25/910925870138_EU/product) |
| 11 | BY121P G6 LED250/UE840 PSU NB (911401555145) | highbay | 25000 / 130 (192.3) | 4000 | >80 | 55° | 22 | IP66 | 430×430×95 | IES ✓ (25220.6 lm) | [datasheet](https://dev.signify.com/api/assets/v1/file/Signify/content/911401555145_EU.en_BG.PROF.FP/BY121P_G6_LED250_UE840_PSU_NB.pdf) |
| 12 | BY121X G6 LED250/840 SIA WB H4 (911401555645) | highbay | 25000 / 137 (182.5) | 4000 | >80 | 90° | 25 | IP65 | 430×430×138 | IES ✓ (25206.8 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401555645_EU.en_AA.PROF.FP-1/BY121X_G6_LED250_840_SIA_WB_H4.pdf) |
| 13 | BY120P G5 LED105S/865 PSU WB (911401630108) | highbay | 10500 / 63 (166.7) | 6500 | >80 | 85°×85° | 25 | IP65 | 290×290×90 | IES ✓ (10501.2 lm) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/911401630108_EU.en_AA.PROF.FP-1/Localized_commercial_leaflet_911401630108_en_AA.pdf) |
| 14 | BVP103 80_120_160S/830_840_857 S (911401846888) | floodlight | 16100 / 115 (140.0) | 3000/4000/5700 | ≥80 | 30°×80° | — | IP66 | 309×427×69 | IES ✓ (16086 lm) | [datasheet](https://www.signify.com/api/assets/v1/file/Signify/content/911401846888_EU.en_AA.PROF.FP/BVP103_80_120_160S_830_840_857_S.pdf) |
| 15 | BVP130 LED210-4S/740 PSU S ALU C1KC3 (912300023664) | floodlight | 21000 / 141 (148.9) | 4000 | 70 | 70°×21° | — | IP66 | 340.5×422×67.4 | IES ✓ (23719.9 lm test flux) | [datasheet](https://www.lighting.philips.com/api/assets/v1/file/Signify/content/912300023664_EU.en_AA.PROF.FP/Localized_commercial_leaflet_912300023664_en_AA.pdf) |
| 16 | BGP704 LED100-4S/740 II DM32 MSP CLO-DDF (910925868792) | street | 9016 / 57 (158.2) | 4000 | 70 | 65°×39° | — | IP66 | 657×360×245 | IES ✓ (10000 lm module test) | [datasheet](https://www.signify.com/api/assets/v1/file/Signify/content/910925868792_EU.en_BG.PROF.FP/BGP704_LED100_4S_740_II_DM32_MSP_CLO_DDF.pdf) |
| 17 | RS350B 39S/PW930 WIA-E WB BK (910505102749) | spot | 4000 / 32 (125.0) | 3000 | >90 | 36° | — | IP20 | 163×163×84 | IES ✓ (4010.2 lm) | [datasheet](https://www.signify.com/api/assets/v1/file/Signify/content/910505102749_EU.en_AA.PROF.FP/RS350B-39S-PW930-WIA-E-WB-BK_Product-Datasheet.pdf) |
| 18 | ST321T 27S/830 PSU WB BK (910505101043) | track | 2850 / 23.5 (121.3) | 3000 | >80 | 36° | 22 | IP20 | 187×118×197 | analytic 36° | [datasheet](https://acc.signify.com/api/assets/v1/file/Signify/content/910505101043_EU.en_BG.PROF.FP/Localized_commercial_leaflet_910505101043_en_BG.pdf) |

"—" in the UGR column = no UGR field in the retrieved datasheet → `ugr_rating: null`.

## Per-model verification notes

1. **DN142B** — full datasheet read. Beam 60° is the luminaire spread (source angle is "-").
   A white-reflector (WR) sibling's LDT was found in search but **not** used: different optic.
2. **DN140B** — full datasheet read. IP20/54 (front IP54). Photometry API returned
   "Not Found" for this 12NC → analytic distribution from the published 60° spread.
3. **DN572B** — datasheet read. Discrepancy noted: datasheet rated efficacy 164 lm/W does not
   match its own 2400 lm / 10.8 W (= 222.2); the product page states 222 lm/W. Computed
   222.2 used. Search index showed an LDT for this 12NC (older 2015 test: 2365 lm / 14.8 W)
   but the live API returns "Not Found" → analytic 80°.
4. **Panel OC W60L60** — specs from its product page (3600 lm, 26 W, UGR19, 90°, IP20/44).
   The page text carries no dimensions; overall dims 595×595×61 taken from the BN6
   eco-packaging variant datasheet of the *same luminaire*
   ([911401800887](https://www.signify.com/api/assets/v1/file/Signify/content/911401800887_EU.en_AA.PROF.FP/Localized_commercial_leaflet_911401800887_en_AA.pdf),
   packaging-only difference; that variant lists IP20/40, the OC page lists IP20/44 — OC value used).
5. **Panel W30L120** — full datasheet read (1195×295×70).
6. **Panel NOC IP65** — full datasheet read; UGR CEN 22 (opal, no optic cover), spread 120°.
7. **BN126C 41S** — full datasheet read. Formal IP field is IP20 (headline line says IP20/40;
   the formal ingress field IP20 is recorded).
8. **BN126C 64S** — CCT-selectable 3000/4000 K; `cct_k` 4000. The IES endpoint returned a ZIP
   of three byte-identical files named `BN126C LED64S_830_40_65 PSD L1200_0/1/2.ies`
   ([LUMCAT] 911401850287, 6401 lm, 45.5 W); one copy saved as the model file. The "_65"
   suffix is the multi-CCT family file name; the 12NC matches this SKU exactly.
9. **LL241X** — datasheet read; spread 84° × 84°. Mounting recorded as `suspended`
   (trunking-rail luminaire). IES [LUMINAIRE] reads "LL241X 53S/840 NE PSU WB WH" (same product).
10. **LL243X** — product page read: 16000 lm, 80 W, 200 lm/W, UGR19, IP20, L3400 mm,
    optic "Narrow beam" with **no numeric spread published** → `beam_deg: null`; the real
    IES carries the distribution. Length 3400 from the page (IES luminous opening 3.400 m);
    80×50 profile from the LL241X datasheet (same trunking family; IES opening width 68 mm).
11. **BY121P** — datasheet read; IES header 25220.6 lm / 130 W matches.
12. **BY121X** — datasheet read; IP65 (X = sensor-ready variant, taller: 138 mm).
13. **BY120P G5** — datasheet read; spread 85° × 85°, 6500 K.
14. **BVP103** — datasheet read. All-in multi-lumen: selectable 7500–16100 lm, CCT
    3000/4000/5700 K, single published power 115 W. Recorded at max setting
    (16100 lm / 115 W = 140.0 lm/W, matching the datasheet's 140 lm/W figure).
    Mounting bracket (adjustable) → `surface`. No UGR field.
15. **BVP130** — datasheet read; spread 70° × 21°. IES test flux 23719.9 lm exceeds the
    21000 lm rating (lab test value); rated lumens used in JSON, file kept as manufacturer data.
16. **BGP704** — datasheet read; spread 65° × 39° in its own datasheet; post-top Ø60 mm → `pole`.
    IES test flux 10000 lm is the LED100 module value; rated CLO output is 9016 lm at 57 W.
17. **RS350B** — datasheet read; PremiumWhite CRI >90; no UGR field in datasheet → null.
18. **ST321T** — datasheet read; track projector, spread 36°. Photometry API "Not Found"
    → analytic 36°.

## Photometry summary

- **15 of 18 models have real manufacturer IES files** in `photometry/` (LM-63-2002,
  header-verified against each model's 12NC/name; see "lm in file" column above).
- **3 analytic**: DN140B (60°), DN572B (80°), ST321T (36°) — Signify's photometry API
  returns HTTP 400 "Create Session API Data - Not Found" for these 12NCs on both the IES
  and LDT endpoints (retried with en_GB/en_US locales; same result).

## Dropped models and dead ends

- **DN610B 20S/840UE PSU-E WR WH** (LuxSpace Compact) — lumens/watts verified (2000 lm / 10.8 W)
  but its datasheet beam spread is "−" (unpublished) and the photometry API has no file →
  dropped: no honest photometry entry possible.
- **BRP102 LED103/730 II SDM10** (CoreLine Malaga street) — specs verified (9240 lm / 69 W)
  but beam spread unpublished ("Distribution medium" optic only) and no photometry file →
  dropped; street category covered by BGP704.
- **GD351B 39S/840 PSU-E MB FG WH** (GreenSpace Accent Gridlight) — 4200 lm / 29 W verified,
  but only "Medium beam" is published (no numeric spread in the family leaflet) and no
  photometry file exists for its own 12NC (a sibling 830 WIA-E LDT was found and rejected —
  different SKU). Dropped.
- **BY122P G5 LED250S/840 PSU NB** — fully verified with IES, but dropped in trimming:
  duplicates BY121P G6's 25000 lm / 55° narrow-beam profile at lower efficacy (144 W vs 130 W).
- **RC132V G6 All-in 940** — dropped: multi-lumen 3100/3600/4300 lm vs "38 W, 26 W" pairing
  ambiguous in retrieved sources.
- **ClearAccent (RS060B/RS061B)** — no Signify-domain source found (site-restricted search
  returned nothing; only retailer/manuals.plus/DIALux conversions) → not used. GreenSpace
  Accent covers the spot/track requirement.
- **BVP140 / Ledinaire BVP165 floodlights** — only retailer specs found; replaced by
  BVP103/BVP130 with Signify datasheets.
- **RS781B LuxSpace Accent Adjustable** — considered (4100 lm / 29 W / 3000 K on product
  page), not included; RS350B + ST321T cover spot/track.

## Files

- `philips_models.json` — 18 models (downlight 3, panel 3, batten 4, highbay 3,
  floodlight 2, street 1, spot 1, track 1).
- `photometry/` — 15 manufacturer IES files named by model slug.
