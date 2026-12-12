# Hiqeo Seed Pitch Deck: Design Direction

## Design Read (R-37)
Reading this as: 12-slide 16:9 seed investor pitch deck for **Hiqeo** (Indonesian offline mountain navigation and social hiking companion), targeting outdoor-tech / pre-seed investors in Bahasa Indonesia.

**Dial: ENERGY 2 / RHYTHM 3 / MOTION 1**
- **ENERGY 2 (Balanced):** Authoritative typography (`Plus Jakarta Sans`), large tabular financial KPIs, restrained dark cover/closing framing without neon noise.
- **RHYTHM 3 (Asymmetric / Varied):** No two consecutive slides share the same composition (Dark Topo Cover -> 1+2 Asymmetric Problem -> Phone Mockup Split -> Baseline+2-Col Pricing -> Concentric TAM/SAM/SOM -> 3-Step Flow -> 4-Node Timeline -> Matrix Table -> Hero KPI+Ledger -> Financial Table+Pills -> 2-Col Team -> Dark Ask+Donut).
- **MOTION 1 (Hover & State Transitions Only):** Static print-ready 16:9 presentation slides with crisp interactive button hover/active/focus transitions; zero endless loops or distracting animations, honoring `prefers-reduced-motion: reduce`.

## Palette & Contrast Locks (R-01, R-25, R-29)
- **Canvas:** `#F8FAF9` (Off-White content slides), `#0D1F1B` (Deep Alpine Forest on Slide 1 Cover and Slide 12 Closing).
- **Core Brand:** `#14532D` (Pine Emerald on light surfaces, `8.69:1`), `#10B981` (Bright Emerald strictly on dark surfaces `#0D1F1B`/`#132A24`, `5.98:1-6.74:1`), `#FFFFFF` / `#ECFDF5` / `#D1FAE5` surface tints.
- **Single Focal Accent:** `#F97316` (Safety Amber/Orange) reserved exclusively for safety-critical callouts (`BEP`, `SOS`/`CTA`, and Slide 12 Platform Publication share), paired with `#111827` text (`6.33:1`) or `#0D1F1B`/`#132A24` (`5.41:1-6.10:1`), and `#C2410C` where orange text appears on `#F8FAF9` (`4.94:1`).
- **UI Boundaries:** `--border-light: #7D8E84` (`>= 3.30:1` on light surfaces), `--border-dark: #4D7C6B` (`>= 3.19:1` on dark cards).

## Purpose-Gate Rationale (R-31)
- **R-01 (Gradients):** Slide 4 `.price-card--featured` uses a subtle top mint fade and Slide 12 `.ask-cta` uses a subtle emerald-to-orange horizontal wash solely to distinguish the primary conversion tier (`Starter`) and final investor CTA band from static cards.
- **R-04 (Icons):** Geometric shield, cloud, and modular-grid line icons on Slide 2 map directly to trail safety, mountain weather, and fragmented apps (zero decorative sparkles/emojis).
- **R-06 (Typography):** `Plus Jakarta Sans` (loaded locally offline from `assets/fonts/`) delivers geometric legibility at `1920x1080` projection scale; uppercase wide-tracked `.eyebrow` labels (`0.16em`) serve as quick section index anchors across 12 slides.
- **R-07 (Background Texture):** Slide 1 `.cover-topo` uses topographic contour curves and elevation rings as a direct domain motif for offline mountain trail mapping.
- **R-11 (Border Radius):** Strictly constrained to 3 functional tokens: `--radius-sm` (`8px` badges/buttons/controls), `--radius-md` (`14px` rows/banners/sub-panels), and `--radius-lg` (`20px` major cards/hero frames), plus `50%` solely for circular avatars/markers.
- **R-12 (Shadows):** Applied selectively only to `.stage-frame` and `.price-card--featured` to lift the primary stage and featured pricing tier off the ground plane.
- **R-14 (Card Hierarchy):** Slide 2 breaks uniform 3-card symmetry via an asymmetric `1 + 2` split prioritizing the safety-critical risk (`Risiko Tersesat Tinggi`); Slide 4 separates the permanent free safety baseline (`Free Rp0`) from the 2-column monetization split (`Starter` vs `Tahunan`).
- **R-19 (Motion):** Hover/active transitions (`0.18s ease`) appear only on interactive navigation controls (`MOTION 1`), disabled automatically under `prefers-reduced-motion: reduce`.
