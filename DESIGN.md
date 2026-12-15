# Design

The interface follows the method of [unslop](https://github.com/heydamir/unslop) by Damir Sokolovsky ([@heydamir](https://x.com/heydamir)), licensed CC BY 4.0, adapted from web to SwiftUI.

**Product.** Recovery, strain and sleep scores for one person, from their own Apple Watch.
**Character.** Exact, calm, quietly physical.
**World.** A sports-science lab at night: instruments, readouts, graphite.
**Moments.** The three score rings on Overview, and the HRV line against its normal range on Recovery.
**Signature.** The live sync dot: green while data is fresh, blue while reading, grey when stale.

Rules applied

- Graphite surfaces only (`#0E0E0F` page, `#18181A` card, `#222224` raised); hairlines are white at 8%
- Three text roles: primary `#EDEDED`, secondary `#A1A1A6`, muted `#7C7C82`
- Colour carries meaning only: green/yellow/red for recovery, blue for strain, periwinkle for sleep, sleep stages light to dark by depth
- 4pt spacing grid; card padding 16, page edges 16, section gaps 24
- Two weights (regular, medium), monospaced digits for every figure, sentence case
- One chart per section, one accent per chart, muted gridlines, normal range drawn as a band
- Motion only where it explains: rings fill once, figures tween, selection haptic when the day changes
