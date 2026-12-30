# Coffeeshop POS

Coffeeshop is an offline-first Android point-of-sale portfolio demo. Run a fictional shop on a phone or tablet and save a cash or manual QR sale without a connection. Sales stay on that device by default. With test sync configured, check the receipt to see whether the server has accepted the sale. The bundled QR is a non-payable example. The cashier checks payment independently. Sync only transfers receipts.

- [PRD: what visitors try and how we measure it](docs/prd.md)
- [TRD: checkout, sync and release gates](docs/trd.md)
- [Release gate: the per-commit checklist before publication](docs/release-gate.md)
- [System design: components, outage recovery, migrations and HTTP examples](docs/system-design.md)
- [Rakit UI gaps found while building the register](docs/rakit-gaps.md)
- [Design system: espresso and black](DESIGN.md), with a [tablet prototype](docs/prototypes/espresso.html)

The register is in [apps/pos](apps/pos/README.md): a Flutter tablet app that reads the bundled [catalog fixture](fixtures/README.md) and stores sales and receipts in device SQLite, so they survive a restart offline. It runs local-only by default. Built with `--dart-define=SYNC_API_URL=…`, it also queues each sale and uploads it to the local test API in [services/api](services/api/README.md) (Effect, TypeScript, Worker and D1), retry-safe across lost replies, restarts and resets; see [fault scenarios](docs/fault-scenarios.md). There is no payment API, online simulator, web admin or Clerk integration.

## License

The project's own source code for the [POS app](apps/pos/) and [API](services/api/) is licensed under the [Apache License, Version 2.0](LICENSE).

Third-party code and assets retain their own licenses and copyright notices. [Rakit UI](https://github.com/naufaldi/flutter_ui_payment/blob/v0.12.1/LICENSE) uses the MIT License. The bundled Plus Jakarta Sans fonts use the [SIL Open Font License 1.1](apps/pos/assets/fonts/OFL.txt).
