import { Effect, Schema } from "effect"
import {
  BootstrapRequest,
  Capability,
  CashSyncRequest,
  InvalidRequest,
  limits,
  PayloadTooLarge,
  SyncRequest,
  Unauthorized
} from "./contract.ts"
import { bootstrap, revoke, syncSales } from "./sandboxes.ts"

const json = (status: number, body: unknown, headers: Record<string, string> = {}) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store", ...headers }
  })

const problem = (status: number, code: string, headers: Record<string, string> = {}) =>
  json(status, { error: code }, headers)

const bearer = (request: Request) => {
  const match = /^Bearer (\S+)$/.exec(request.headers.get("authorization") ?? "")
  return match !== null && Schema.is(Capability)(match[1]) ? Effect.succeed(match[1]) : Effect.fail(new Unauthorized())
}

/** Reads at most `limitBytes` of the body; larger bodies fail before JSON parsing. */
const readBody = (request: Request, limitBytes: number) =>
  Effect.gen(function* () {
    const declared = Number(request.headers.get("content-length") ?? "0")
    if (declared > limitBytes) return yield* new PayloadTooLarge({ limitBytes })
    const text = yield* Effect.promise(async () => {
      if (request.body === null) return ""
      const reader = request.body.getReader()
      const chunks: Array<Uint8Array> = []
      let size = 0
      for (;;) {
        const { done, value } = await reader.read()
        if (done) break
        size += value.byteLength
        if (size > limitBytes) {
          await reader.cancel()
          return undefined
        }
        chunks.push(value)
      }
      const bytes = new Uint8Array(size)
      let offset = 0
      for (const chunk of chunks) {
        bytes.set(chunk, offset)
        offset += chunk.byteLength
      }
      return new TextDecoder().decode(bytes)
    })
    if (text === undefined) return yield* new PayloadTooLarge({ limitBytes })
    return text
  })

const decodeBody = <S extends Schema.Top & { readonly DecodingServices: never }>(
  schema: S,
  request: Request,
  limitBytes: number
) =>
  Effect.gen(function* () {
    const text = yield* readBody(request, limitBytes)
    const value = yield* Effect.try({
      try: () => JSON.parse(text) as unknown,
      catch: () => new InvalidRequest({ code: "malformed_json", message: "Body is not JSON" })
    })
    return yield* Schema.decodeUnknownEffect(schema)(value, { onExcessProperty: "error" }).pipe(
      Effect.mapError((error) => new InvalidRequest({ code: "invalid_body", message: error.message }))
    )
  })

const sandboxPath = /^\/v1\/sandboxes\/([A-Za-z0-9-]{1,64})$/
const syncPath = /^\/v1\/sandboxes\/([A-Za-z0-9-]{1,64})\/(?:cash-)?sales:sync$/

const route = (request: Request) => {
  const { pathname } = new URL(request.url)
  const method = request.method

  if (pathname === "/v1/sandboxes") {
    if (method !== "POST") return Effect.succeed(problem(405, "method_not_allowed", { allow: "POST" }))
    return Effect.gen(function* () {
      const capability = yield* bearer(request)
      const body = yield* decodeBody(BootstrapRequest, request, limits.bootstrapBodyBytes)
      const clientIp = request.headers.get("cf-connecting-ip")?.trim().slice(0, 128)
      const { created, sandbox } = yield* bootstrap(body, capability, clientIp ? `bootstrap:${clientIp}` : "bootstrap")
      return json(created ? 201 : 200, sandbox)
    })
  }

  const sandbox = sandboxPath.exec(pathname)?.[1]
  if (sandbox !== undefined) {
    if (method !== "DELETE") return Effect.succeed(problem(405, "method_not_allowed", { allow: "DELETE" }))
    return Effect.gen(function* () {
      yield* revoke(sandbox, yield* bearer(request))
      return new Response(null, { status: 204 })
    })
  }

  const sync = syncPath.exec(pathname)?.[1]
  if (sync !== undefined) {
    if (method !== "POST") return Effect.succeed(problem(405, "method_not_allowed", { allow: "POST" }))
    return Effect.gen(function* () {
      const capability = yield* bearer(request)
      const schema = pathname.endsWith("/cash-sales:sync") ? CashSyncRequest : SyncRequest
      const body = yield* decodeBody(schema, request, limits.syncBodyBytes)
      return json(200, yield* syncSales(sync, capability, body))
    })
  }

  return Effect.succeed(problem(404, "not_found"))
}

/**
 * The whole `/v1` API as a web-standard handler. Hosts provide `Store`,
 * `Throttle` and `WallClock`; every typed failure becomes a distinct status.
 */
export const handle = (request: Request) =>
  route(request).pipe(
    Effect.catchTags({
      InvalidRequest: (error) => Effect.succeed(json(400, { error: error.code, message: error.message })),
      PayloadTooLarge: (error) =>
        Effect.succeed(json(413, { error: "payload_too_large", limitBytes: error.limitBytes })),
      Unauthorized: () => Effect.succeed(problem(401, "unauthorized", { "www-authenticate": "Bearer" })),
      Mismatch: (error) => Effect.succeed(problem(409, error.code)),
      Expired: (error) => Effect.succeed(problem(410, error.code)),
      Throttled: (error) =>
        Effect.succeed(problem(429, "throttled", { "retry-after": String(error.retryAfterSeconds) })),
      // Logs carry only the error category: causes can embed SQL, payloads or
      // credentials, and the client already gets a stable code to act on.
      Unavailable: () =>
        Effect.logError("store unavailable").pipe(Effect.as(problem(503, "unavailable", { "retry-after": "5" })))
    }),
    Effect.catchCause(() => Effect.logError("unhandled defect").pipe(Effect.as(problem(500, "internal_error"))))
  )
