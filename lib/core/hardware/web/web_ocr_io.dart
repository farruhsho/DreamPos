import '../ocr/invoice_ocr.dart';

export 'web_ocr_shared.dart';

/// Browser OCR; native builds never use it.
bool webOcrSupported() => false;

InvoiceOcr createWebInvoiceOcr() => throw UnsupportedError('browser build only');

InvoiceImageSource createWebInvoiceImageSource() => throw UnsupportedError('browser build only');
