# PDFs and plain text

![A two-page PDF ready to export as numbered PNG images](images/pdf-pages.png)

## Choose an output

Select your files in Finder, then choose **Quick Actions → Convert Here with UltraConvert**. You can also drag files into UltraConvert. Pick the output next to each group and click **Convert**.

| Goal | Choose | Result |
|---|---|---|
| Keep diagrams and small print sharp | PDF → PNG | One lossless image per page |
| Share a smaller preview | PDF → JPG or JPEG | One compressed image per page, quality 92 |
| Copy selectable text | PDF → TXT | One UTF-8 file with a form feed between pages |
| Turn a photo or scan into a PDF | Images → PDF | One PDF per input file. Multi-page TIFFs keep their pages |
| Print plain text | Documents → PDF | An A4 PDF for each UTF-8 TXT file |
| Remove formatting | Documents → TXT | A plain-text copy of your document or ebook |

With **Convert Here**, a single page of `Receipt.pdf` becomes `Receipt.png` beside the original. A three-page file creates a single `Receipt-png` folder containing `Receipt-001.png`, `Receipt-002.png` and `Receipt-003.png`. Existing names get a numeric suffix. To keep a batch in another location, choose a destination folder.

If you mix TXT with richer documents, select the TXT files separately to make PDFs. You can also convert TXT to any supported document or ebook format. Markdown and HTML inside a TXT file are treated as literal text.

## Before sharing a result

- **Text extraction can reveal hidden text.** A PDF may contain a searchable layer behind a scanned page, cropped text or words covered by shapes. Review the TXT file before sharing it. Conversion does not securely redact a document.
- **Scans need text recognition first.** If none of the pages contain selectable text, export PNG or JPEG instead. In a mixed document, pages without text stay blank in TXT and a note identifies the limitation. Columns, symbols, spacing and reading order can change. TXT omits graphics and layout.
- **Page images are flat.** They use the visible crop area and rotation at 144 dpi. Links, editable forms, attachments, signatures and selectable text do not carry over. Keep the original when those features matter.
- **PDFs from images** use 144 dpi and a white background for transparent areas. Color profiles and metadata may change. An ICNS file uses the representation supplied by macOS.
- **PDFs from text** use the fonts available on your Mac. UltraConvert compares character counts after Unicode normalization, ignoring whitespace and formatting controls. It stops if characters go missing. This check cannot guarantee identical line breaks, glyph appearance or reading order.

## Limits and setup

Use an unprotected PDF up to 256 MiB and 256 pages. If a PDF is damaged or needs repair, export a fresh copy from the original application. For page images, each side can be up to 16,384 pixels, each page up to 36 megapixels and the total up to 256 megapixels. Large books may need to be split into shorter sections. Text extraction has a 32 MiB engine output limit. TXT to PDF accepts up to 1 MiB, 250,000 characters and 8,000 lines, subject to the PDF page limit.

Open **Help → Check Setup…** and check **Poppler**. If you upgraded in the app and a tool is missing, follow the [installation guide](INSTALL.md#pdf-tools). All conversions use local tools.

## Implementation and verification

[Poppler](https://poppler.freedesktop.org/) provides separate tools for [page metadata](https://manpages.debian.org/trixie/poppler-utils/pdfinfo.1.en.html), [page rendering](https://manpages.debian.org/trixie/poppler-utils/pdftocairo.1.en.html) and [text extraction](https://manpages.debian.org/trixie/poppler-utils/pdftotext.1.en.html). The runtime declares [Poppler](https://formulae.brew.sh/formula/poppler) explicitly, even on systems where another dependency has already installed it. This keeps parsing in cancellable child processes and avoids shipping a separate PDF library inside the public app. [ImageMagick’s policy](https://imagemagick.org/security-policy/) allows writing PDFs from decoded images while blocking PDF input and delegates. [Calibre](https://manual.calibre-ebook.com/en/generated/en/ebook-convert.html) lays out escaped plain text for PDF. [Pandoc](https://pandoc.org/MANUAL.html#option--sandbox) handles document formats with its readers and writers sandboxed.

The [PDF tests](../tests/test_pdf.py) exercise real engines, damaged and encrypted inputs, missing pages, Unicode, multi-image files and output collisions. The [format matrix](../tests/test_format_matrix.py) tests expected conversion pairs independently of the targets displayed by the app. Its optional upstream run verifies downloaded fixtures against [pinned checksums](../tests/upstream-fixtures.json), including the [W3C sample PDF](https://www.w3.org/WAI/ER/tests/xhtml/testfiles/resources/pdf/dummy.pdf).

Run these commands from the source folder with the conversion runtime’s Python interpreter. Only the final command downloads test inputs.

```sh
python -B -m unittest discover -s tests -p test_pdf.py -v
python -B tests/test_format_matrix.py --only image document pdf
python -B tests/test_format_matrix.py --upstream --only image document pdf
```
