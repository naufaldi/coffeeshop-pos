import { Schema } from "effect"
import fixture from "../../../../fixtures/catalog.v1.json" with { type: "json" }

const PositiveIdr = Schema.Int.check(Schema.isGreaterThan(0))

export const CatalogFixture = Schema.Struct({
  version: Schema.Int.check(Schema.isGreaterThan(0)),
  currency: Schema.Literal("IDR"),
  items: Schema.Array(
    Schema.Struct({
      id: Schema.NonEmptyString,
      name: Schema.NonEmptyString,
      priceIdr: PositiveIdr
    })
  ).check(Schema.isMinLength(1))
})

export interface Catalog {
  readonly version: number
  readonly items: ReadonlyMap<string, { readonly name: string; readonly priceIdr: number }>
}

/** Decodes the shared fixture; a malformed or duplicate-ID fixture fails at load. */
export const loadCatalog = (input: unknown): Catalog => {
  const decoded = Schema.decodeUnknownSync(CatalogFixture)(input)
  const items = new Map(decoded.items.map((item) => [item.id, { name: item.name, priceIdr: item.priceIdr }]))
  if (items.size !== decoded.items.length) throw new Error("catalog fixture has duplicate item IDs")
  return { version: decoded.version, items }
}

/** The catalog every sandbox is validated against: `fixtures/catalog.v1.json`. */
export const catalog = loadCatalog(fixture)
