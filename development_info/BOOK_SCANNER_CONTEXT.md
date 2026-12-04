# Book Scanner — Codex Handoff

## Project context

This repository contains a custom barcode/ISBN book scanner. The current scanner can look up an ISBN/EAN-13 and return a generic used-book price.

The motivating failure case was a UK Bloomsbury 1997 paperback of *Harry Potter and the Philosopher's Stone*, ISBN 0-7475-3274-5 / ISBN-13 9780747532743. A generic ISBN lookup returned roughly £11 even though the physical copy was a genuine first edition, first impression. The first-impression evidence was on the physical book rather than in the barcode alone:

- Bloomsbury, 1997
- copyright credited to Joanne Rowling
- full number line `10 9 8 7 6 5 4 3 2 1`
- first-impression issue points such as the duplicated `1 wand` on page 53
- appropriate early-cover / rear-cover issue points

The key design lesson is that ISBN is frequently an edition-family identifier rather than a unique printing/state identifier. Generic ISBN price must therefore not be treated as the final valuation for collectible books.

## Collection profile relevant to screening

The collection consists mainly of books brought from the UK, Germany and Italy. Most likely acquisition/publication period is roughly 1992–2000, although older and later books can occur.

The collection contains many art/design/architecture books, including Thames & Hudson and TASCHEN titles. Some copies may be old new-stock and still sealed in publisher shrink-wrap.

The main goal is not to accurately price every collectible automatically. The scanner should minimize the risk of silently classifying a valuable physical variant as an ordinary cheap book.

## Desired scanner behavior

Implement a two-stage workflow.

### Stage 1 — fast barcode scan

For every ISBN/EAN scan:

1. Normalize ISBN-10 / ISBN-13 / EAN.
2. Retrieve ordinary bibliographic metadata and generic used-market price if the app already does this.
3. Run a separate collectible-risk classifier.
4. Display ordinary price and collectible-risk status independently.

Do not display a generic price as though it were a definitive valuation when collectible-risk is high.

Suggested UI states:

- `NORMAL`
- `CHECK CONDITION`
- `REVIEW EDITION`
- `HIGH-VALUE VARIANT POSSIBLE`

For a high-risk match, show a message equivalent to:

`HIGH-VALUE VARIANT EXISTS — generic ISBN price may be misleading. Inspect copyright/edition page.`

### Stage 2 — physical-edition verification

For flagged books, request one or more photographs:

- copyright / edition page
- title page
- front and rear cover
- spine
- dust jacket if present
- limitation/signature page if present

Use OCR or image analysis to extract:

- publisher
- publication year
- edition wording
- impression / printing number line
- `First edition`, `First published`, `First printing`
- signed / numbered / limited edition wording
- edition size
- special issue/state markers
- binding type
- presence of dust jacket
- sealed / shrink-wrapped condition

The result should be a structured `physical_variant` record rather than overwriting generic ISBN metadata.

## Exact-watchlist concept

Maintain a small curated table of ISBN/EAN values for which a valuable printing/state is known to exist.

An exact watchlist hit DOES NOT mean that the scanned copy is valuable. It means that generic ISBN pricing is unsafe and the physical book must be inspected.

For this collection, prioritize UK / German / Italian / European editions, especially approximately 1992–2000.

Examples worth supporting include:

- `9780747532699` — *Harry Potter and the Philosopher's Stone*, Bloomsbury UK hardcover. First impression is extremely valuable; later impressions with the same ISBN can be much cheaper.
- `9780747532743` — *Harry Potter and the Philosopher's Stone*, Bloomsbury UK paperback. First impression is several-thousand-euro territory; later impressions share the ISBN.
- `9780747542155` — *Harry Potter and the Prisoner of Azkaban*, Bloomsbury UK hardcover. Early state/printing matters.
- `9780333710937` — *The Gruffalo*, UK hardcover. Genuine 1999 first printing is highly collectible.
- `9780002245845` — *A Game of Thrones*, Voyager UK hardcover. First printing deserves inspection.
- `9780590541787` — *Northern Lights*, UK first-edition family. First-issue details matter.
- `9788877827029` — Italian *Harry Potter e la pietra filosofale*. Early Salani state/printing can be valuable.
- TASCHEN collector editions / SUMO / Art Editions should be auto-flagged even when not yet in the exact ISBN watchlist.

Treat this as a starter list, not a complete or permanently accurate market database.

## Generic high-risk rules

In addition to exact ISBN matches, flag when metadata or OCR contains combinations such as:

- TASCHEN + `SUMO`
- `Collector's Edition`
- `Art Edition`
- `limited edition`
- `numbered`
- `signed`
- unusually small edition size
- original publisher + publication year matching the work's first publication year
- first-edition wording combined with a collectible author/title
- large discrepancy between low median ISBN price and very high specialist listings
- unusually low market supply
- old new-stock / publisher-sealed copy of an out-of-print art/design book

A phrase such as `First published` alone is only a weak signal. It must not automatically imply high value.

## Price logic

Keep these concepts separate:

- `ordinary_isbn_price`
- `collector_variant_possible`
- `verified_printing_or_state`
- `condition`
- `collector_value_estimate`

Never infer `collector_value_estimate` solely from ISBN.

Asking prices are useful for anomaly detection but are not equivalent to realized auction prices.

If specialist-market prices show extreme dispersion for one ISBN, that dispersion itself should raise collectible-risk.

## Condition

Condition can materially affect value.

Record at least:

- sealed / original shrink-wrap
- dust jacket present
- jacket condition
- spine fading
- creases / tears / delamination
- writing / ownership inscription
- ex-library marks
- loose or missing pages
- binding tightness

For some old-stock art books, sealed condition may be unusual enough to warrant a manual review even when the ordinary used edition is not rare.

## Existing scanned data

If present, the following CSVs accompany this handoff:

- `books_combined_unique_flagged.csv`
  - combined from multiple old scanner exports
  - one row per normalized ISBN/barcode
  - exact duplicate scan rows removed
  - includes first-pass rarity-screening fields

- `high_value_isbn_watchlist.csv`
  - initial experimental watchlist
  - broader than the final UK/Germany/Italy 1992–2000 focus
  - treat as seed data, not authoritative truth
  - refine toward European editions relevant to the collection

The previous merge contained 260 unique ISBN/barcodes.

## Important implementation principle

Optimize for asymmetric error cost:

`Missing a €3,000 book is much worse than asking the user to inspect 20 ordinary €15 books.`

Therefore the risk classifier should tolerate false positives, while the final valuation step should be conservative.

## Suggested data model

```text
BookScan
  raw_barcode
  isbn10
  isbn13
  title
  author
  publisher
  publication_year
  ordinary_isbn_price
  currency
  risk_level
  risk_reasons[]
  watchlist_match
  requires_physical_check

PhysicalVariant
  edition_statement
  printing_number
  number_line
  binding
  dust_jacket
  sealed
  signed
  numbered
  limitation
  issue_points[]
  condition_notes[]
  photos[]
  verified_collectible_variant
  collector_value_low
  collector_value_high
  valuation_confidence
  valuation_sources[]
```

Adapt this to the repository's existing architecture rather than introducing a parallel model unnecessarily.

## First task for Codex

Start by inspecting the existing repository and understanding:

1. language/framework
2. current barcode normalization
3. current price-data source
4. current storage model
5. current scan UI
6. whether metadata lookups are local or network-based

Then propose the smallest maintainable change that adds collectible-risk screening without breaking the fast scanning workflow.

Do not implement a large rewrite before showing the plan.

After understanding the codebase, implement:

1. normalized ISBN/EAN lookup
2. watchlist-backed risk warnings
3. configurable heuristic rules
4. a UI prompt for physical-edition inspection
5. tests reproducing the Harry Potter failure case:
   - ISBN `9780747532743`
   - generic price may be low
   - scanner must still flag `HIGH-VALUE VARIANT POSSIBLE`
6. support for updating the watchlist from CSV without changing application code
