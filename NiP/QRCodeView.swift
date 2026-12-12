//
//  QRCodeView.swift
//  NiP
//
//  Zwei Codes: Spieladresse (für Geräte mit App) und WLAN (für Gäste, die
//  per Kamera dem Hotspot beitreten wollen).
//

import SwiftUI
import CoreImage.CIFilterBuiltins

struct QRCodeView: View {
    enum Mode: String, CaseIterable, Identifiable {
        case game, wifi
        var id: String { rawValue }
        var title: String {
            switch self {
            case .game: return "Spiel"
            case .wifi: return "WLAN"
            }
        }
    }

    let url: URL
    let ssid: String
    let password: String
    let dismiss: () -> Void

    @State private var mode: Mode =
        UserDefaults.standard.string(forKey: "qrMode") == "wifi" ? .wifi : .game
    @State private var copied = false

    private var payload: String? {
        switch mode {
        case .game:
            return url.absoluteString
        case .wifi:
            guard !ssid.isEmpty else { return nil }
            return "WIFI:T:WPA;S:\(Self.escaped(ssid));P:\(Self.escaped(password));;"
        }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                Picker("Code", selection: $mode) {
                    ForEach(Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 24)

                if let payload, let image = Self.qrImage(for: payload) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 260)
                        .padding(16)
                        .background(.white, in: RoundedRectangle(cornerRadius: 16))
                        .accessibilityLabel(mode == .game ? "QR-Code für die Spieladresse" : "QR-Code für das WLAN")
                } else {
                    ContentUnavailableView(
                        "Hotspot nicht hinterlegt",
                        systemImage: "wifi.slash",
                        description: Text("Trage in den Einstellungen den Hotspot-Namen ein.")
                    )
                    .frame(height: 300)
                }

                VStack(spacing: 4) {
                    Text(mode == .game ? "Spiel beitreten" : "WLAN beitreten")
                        .font(.headline)
                    Text(mode == .game ? url.absoluteString : ssid.isEmpty ? "—" : ssid)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                Button {
                    if let payload {
                        UIPasteboard.general.string = payload
                        copied = true
                    }
                } label: {
                    Label(copied ? "Kopiert" : "Kopieren",
                          systemImage: copied ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.bordered)
                .controlSize(.large)

                Text(mode == .game
                     ? "Für Geräte mit installierter App."
                     : "Gäste scannen den Code mit der Kamera und sind automatisch im WLAN.")
                    .font(.footnote)
                    .foregroundStyle(.tertiary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }
            .padding(.vertical, 20)
            .navigationTitle("QR-Code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Fertig", action: dismiss)
                }
            }
        }
    }

    /// Sonderzeichen nach dem WLAN-QR-Standard maskieren.
    private static func escaped(_ value: String) -> String {
        var result = ""
        for character in value {
            if "\\;,:\"".contains(character) { result.append("\\") }
            result.append(character)
        }
        return result
    }

    nonisolated static func qrPNGData(for string: String) -> Data? {
        qrImage(for: string)?.pngData()
    }

    private nonisolated static func qrImage(for string: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"

        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        guard let cgImage = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cgImage)
    }
}
