# Fixtures

`catalog.v1.json` is the fictional Coffeeshop menu and its labelled example history. Prices are whole rupiah. Item IDs are stable: a new menu ships as a new numbered file, never an edit to a published one.

The app bundles a byte-identical copy at `apps/pos/assets/catalog.v1.json`; `apps/pos/test/catalog_fixture_test.dart` fails when the two differ.
