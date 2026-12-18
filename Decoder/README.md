# Bundled image decoder

`dcraw.c` is Dave Coffin's dcraw9.28, fetched from https://github.com/ncruces/dcraw/blob/master/dcraw.c . Its original copyright and redistribution terms are retained at the top of the complete, unmodified source. We include that full source alongside our executable (the source-offer option in those terms). The QuickTake100 decoder and Kodak RADC/QuickTake150 decoder are selected from the QTK header.

Build on macOS:

    clang -O2 -DNO_JASPER -DNO_JPEG -DNO_LCMS dcraw.c -lm -liconv -o ../Resources/quicktake-decode

The app invokes the bundled native process with separate arguments and a validated QTK file, requesting TIFF output. It then creates a standard JPEG preview/export with AppKit. There is no Python/runtime download dependency. Decoder subprocesses have a deadline; raw originals are preserved. Decoding never sends a camera command.
