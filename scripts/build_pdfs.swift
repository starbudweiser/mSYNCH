import AppKit
import Foundation
import WebKit

// Génère un PDF vectoriel haute qualité à partir d'un fichier HTML via WKWebView natif macOS.
final class PdfRenderer: NSObject, WKNavigationDelegate {
    let webView: WKWebView
    let outPath: String

    init(htmlURL: URL, outPath: String) {
        let cfg = WKWebViewConfiguration()
        self.webView = WKWebView(frame: NSRect(x: 0, y: 0, width: 794, height: 1123), configuration: cfg)
        self.outPath = outPath
        super.init()
        self.webView.navigationDelegate = self
        self.webView.loadFileURL(htmlURL, allowingReadAccessTo: htmlURL.deletingLastPathComponent().deletingLastPathComponent())
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            let pdfCfg = WKPDFConfiguration()
            webView.createPDF(configuration: pdfCfg) { result in
                switch result {
                case .success(let data):
                    do {
                        try data.write(to: URL(fileURLWithPath: self.outPath), options: .atomic)
                        print("PDF généré : \(self.outPath)")
                        exit(0)
                    } catch {
                        fputs("Erreur écriture PDF : \(error)\n", stderr)
                        exit(1)
                    }
                case .failure(let err):
                    fputs("Erreur rendu PDF : \(err)\n", stderr)
                    exit(1)
                }
            }
        }
    }
}

guard CommandLine.arguments.count >= 3 else {
    fputs("Usage: swift build_pdfs.swift <input.html> <output.pdf>\n", stderr)
    exit(1)
}

let app = NSApplication.shared
app.setActivationPolicy(.prohibited)
let renderer = PdfRenderer(
    htmlURL: URL(fileURLWithPath: CommandLine.arguments[1]),
    outPath: CommandLine.arguments[2]
)
withExtendedLifetime(renderer) {
    app.run()
}
