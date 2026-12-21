# Coffeeshop POS

Coffeeshop is an offline-first Android point-of-sale portfolio demo. Run a fictional shop on a phone or tablet and save a cash sale without a connection. Sales stay on that device by default. With test sync configured, check the receipt to see whether the server has accepted the sale. QRIS is simulated and cannot move money.

- [PRD: what visitors try and how we measure it](docs/prd.md)
- [TRD: architecture, diagrams, pinned stack and release gates](docs/trd.md)
- [Rakit UI gaps found while building the register](docs/rakit-gaps.md)
- [Design system: espresso and black](DESIGN.md), with a [tablet prototype](docs/prototypes/espresso.html)

The register is in [apps/pos](apps/pos/README.md): a Flutter tablet app that reads the bundled [catalog fixture](fixtures/README.md) and stores cash sales and receipts in device SQLite, so they survive a restart offline. It runs local-only by default. Built with `--dart-define=SYNC_API_URL=…`, it also queues each sale and uploads it to the local test API in [services/api](services/api/README.md) (Worker + D1), retry-safe across lost replies, restarts and resets; see [fault scenarios](docs/fault-scenarios.md). Simulated QRIS, the web admin and Clerk are not implemented yet.

## License

The project's own source code for the [POS app](apps/pos/) and [API](services/api/) is licensed under the [Apache License, Version 2.0](LICENSE).

Third-party code and assets retain their own licenses and copyright notices. [Rakit UI](https://github.com/naufaldi/flutter_ui_payment/blob/v0.12.1/LICENSE) uses the MIT License. The bundled Plus Jakarta Sans fonts use the [SIL Open Font License 1.1](apps/pos/assets/fonts/OFL.txt).
