# Coffeeshop POS

Coffeeshop is an offline-first Android point-of-sale portfolio demo. Run a fictional shop on a phone or tablet, save a cash sale without a connection, and see the same receipt sync when the network comes back. QRIS is simulated and cannot move money.

- [PRD: what visitors try and how we measure it](docs/prd.md)
- [TRD: architecture, diagrams, pinned stack and release gates](docs/trd.md)
- [Rakit UI gaps found while building the register](docs/rakit-gaps.md)
- [Design system: espresso and black](DESIGN.md), with a [tablet prototype](docs/prototypes/espresso.html)

The register is in [apps/pos](apps/pos/README.md): a Flutter tablet app that reads the bundled [catalog fixture](fixtures/README.md) and stores cash sales and receipts in device SQLite, so they survive a restart offline. It runs local-only by default. Built with `--dart-define=SYNC_API_URL=…`, it also queues each sale and uploads it to the local test API in [services/api](services/api/README.md) (Worker + D1), retry-safe across lost replies, restarts and resets; see [fault scenarios](docs/fault-scenarios.md). Simulated QRIS, the web admin and Clerk are not implemented yet.
