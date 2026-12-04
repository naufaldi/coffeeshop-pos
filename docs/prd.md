# Coffeeshop POS — Product Requirements

**Approved direction · 4 December 2026 · portfolio demo, not a merchant service**

A reviewer should be able to open Coffeeshop on an Android phone or tablet, ring up a fictional sale with no connection, restart the app, and recover the same receipt. Reconnect to see it sync without duplication. This is the portfolio story: a familiar Indonesian checkout that behaves correctly when the network does not.

## Why build this

An online-only checkout can make a connection failure look like a lost sale or a failed payment. The product hypothesis is that separating “saved on this register,” “synced,” and “payment confirmed” makes the next action clearer. Coffeeshop gives us a small, realistic setting to demonstrate that distinction, rather than claiming to replace a shop's register. The business goal is portfolio evidence for hiring and peer review, not revenue, merchant onboarding or volume.

Use a fictional, single-counter coffee shop: Es Kopi Susu, iced tea and Roti Bakar; fixed whole-rupiah prices, Bahasa Indonesia-first copy, cash and labelled simulated QRIS. A phone should work for a small counter; a landscape tablet can keep the catalog and cart visible together. The catalog, receipts and payment attempts are synthetic. The app does not invite visitors to enter real customer or payment data.

### Research and limits

| Evidence | Product decision | What it does not establish |
| --- | --- | --- |
| [BPS, Statistik E-Commerce 2023](https://www.bps.go.id/id/publication/2025/01/30/d52af11843aee401403ecfa6/statistik-e-commerce-2023.html), p. 28 and Appendix 14: 95.33% of Indonesian e-commerce businesses used instant messaging for online sales, 33.29% used social media and 17.80% had marketplace sales accounts. These are channel-use shares, not shares of transactions or mutually exclusive segments. | WhatsApp-style pickup is a credible later story. Instagram and marketplaces can follow evidence from real workflows. | National e-commerce data is not a coffee-shop survey; it does not establish checkout friction, demand for an integration, or which channel any specific store uses. |
| [BPS, Statistik Telekomunikasi Indonesia 2024](https://www.bps.go.id/en/publication/2025/08/29/beaa2be400eda6ce6c636ef8/telecommunication-statistics-in-indonesia-2024.html): 72.78% of the population reported having accessed the internet in 2024. | Make the offline path independently tryable and use controlled interruptions rather than assuming constant connectivity. | Penetration does not measure latency, outages at merchants, or demand for an offline register. |
| [Bank Indonesia, QRIS](https://www.bi.go.id/id/fungsi-utama/sistem-pembayaran/ritel/kanal-layanan/qris/default.aspx): dynamic merchant-presented codes carry the amount; real processing is through approved providers. | Show a familiar amount-bound payment interaction and recovery. Label the demo unmistakably and never emit a payment-capable code. | No provider integration, acceptance, certification, or compliance is claimed. |
| [Rakit UI Blocks](https://rakit-ui.netlify.app/blocks/) and [payment-attempt contract](https://rakit-ui.netlify.app/concepts/payment-attempt/): QRIS display, history, collections and same-attempt recovery can be composed with host data. | Reuse familiar patterns and spend implementation effort on the offline and recovery behavior. | Gallery fixtures are neither device verification for this app nor proof of a working payment provider. |

There are no merchant interviews or field tests yet. To test the product hypothesis, watch a few people try the public walkthrough on their own and note where they confuse local save, sync and payment status. Only consider a chat-order follow-up after seeing how a shop takes orders and reconciles them today. If marketplace integration ever becomes useful, validate seller authorization and terms through [Tokopedia & Shop Partner Center](https://partner.tokopedia.com/docv2/page/tokopedia-shop-isv-seller-developer-onboarding) or [Shopee Open Platform](https://open.shopee.com/) before promising it.

## Who the demo serves

| Persona | Job | What they need to see |
| --- | --- | --- |
| **Portfolio reviewer** (primary) | Decide quickly whether the author can build and explain a reliable mobile flow | A no-login entry, a short reproducible outage walkthrough, and evidence that a retry did not duplicate the sale |
| **Counter operator** (fictional task persona) | Ring up a small order while serving the next customer | Fast item selection, total and change in rupiah, and a receipt that remains visible after the app closes |
| **Signed-in visitor** (optional path) | Try identity and see what survives beyond the local app | A separate temporary Coffeeshop; later, read-only access to their own synced receipts in a browser |

## User stories and acceptance

| ID / release | Story | Acceptance criteria |
| --- | --- | --- |
| P1 / first slice | As a reviewer, I can try the register before creating an account. | From a cold install in airplane mode, **Coba Coffeeshop** opens the seeded catalog and labelled demo history without waiting for the API or Clerk. |
| P2 / first slice | As a counter operator, I can record a cash sale and give correct change. | Two Rp18.000 items plus one Rp12.000 item display Rp48.000 due; Rp50.000 yields Rp2.000 change. Insufficient cash is rejected. If local saving fails, the cart stays editable and no receipt is shown. |
| P3 / first slice | As a reviewer, I can recover a sale I saved with no signal. | After force-closing and reopening the app, the same receipt number, line items and amounts are visible in **Riwayat** with **Tersimpan di perangkat**. |
| P4 / first slice | As a counter operator, I can continue while the cloud is slow. | With cloud attachment or sync unavailable, the next cash sale still saves. Reconnect and retry a sale already accepted by the server; there is one receipt and its sync state becomes **Tersinkron**. |
| P5 / first slice | As a visitor, I can restart without seeing anyone else's data. | Two visits cannot view or alter each other's receipts. Reset names the loss of queued local data, requires confirmation, and restores the fixture; a late reply cannot affect the new visit. After cloud expiry, old receipts stay local until reset and cannot sync into a new visit. |
| P6 / first slice | As a counter operator, I can use a phone or tablet without starting over. | Phone catalog and cart are separate steps; wide tablet shows both when space allows. Rotation/window resize preserves the cart. Checkout and receipt remain reachable at 200% text; touch targets are at least 48 dp. |
| P7 / showcase | As a reviewer, I can try a digital payment failure safely. | The code and receipt say **SIMULASI**; the code cannot initiate a real payment. A lost confirmation leads to **Cek status** on the same attempt; there is one paid demo receipt, no second charge or fake cash conversion. |
| P8 / signed-in addition | As a visitor, I can sign in with Clerk to try a separate Coffeeshop. | Sign-in requires connectivity, never moves guest receipts, and opens a private 24-hour cloud sandbox. Sign-out hides account history on that device. Expiry affects cloud access, not guest checkout. |
| P9 / later admin | As a signed-in visitor, I can inspect what made it to the cloud. | The read-only admin lists only receipts synced into that account's current sandbox; a guest token, another account or an expired sandbox cannot read them. Unsynced device data is not represented as failed. |

## Scope and release order

1. **Local engineering slice:** guest, seeded catalog, fixed-price quantities and cash, local receipt history, private sandbox attach and retry-safe sync using local services. Show the Android phone and tablet flows and a deliberately lost response.
2. **Public guest showcase:** add the fake QRIS flow and recovery, pass the [TRD release gate](trd.md#build-order-and-ci-less-release-gate), and publish the signed APK, short walkthrough and documentation when verified. Make sideloading explicit. API disruption must never make the APK unusable for cash demos.
3. **Signed-in addition:** add optional Clerk mobile sign-in after the native SDK and production-domain checks. The public guest demo need not wait for Clerk. Web admin follows as a read-only companion; it is not a web register.

**Non-goals:** real payments, real customer data, a real merchant launch, billing, inventory, custom-price lines, cash drawer/printing, simultaneous writers, WhatsApp/Instagram ingestion, and marketplace connectors. No collection of visitor checkout PII; signing in with Clerk is optional and uses the account data Clerk needs for authentication.

## How we know it works

These are proposed release targets, not observed results. Record method, device and build in the walkthrough. Use test logs and opt-in reviewer sessions rather than adding analytics to checkout.

| Measure | Target | Evidence |
| --- | --- | --- |
| Unaided first sale | At least four of five invited reviewers reach a saved guest receipt within two minutes of opening the installed app | Observe first sessions; time from launch to receipt, not APK download |
| Status comprehension | At least four of five can explain the difference between locally saved and synced, and all recognize the QR as a simulation | Ask after attempting checkout; note misunderstood copy instead of inferring intent from taps |
| Offline and retry correctness | No missing or duplicate receipts across the release failure scripts | Compare local history and D1 after restart, exact replay, response loss and reset |
| Isolation and safety | Zero successful cross-visit reads/writes and zero payment-capable codes in the release flow | Authorization tests, payload inspection and signed build smoke test |
| Native responsiveness | Baseline cold offline readiness, first sale and cash-save latency on a named budget Android phone; same checkout remains usable under throttling and on tablet | Profile build and device traces; report the baseline rather than claiming a result before measurement |

The portfolio package is the runnable demo, this PRD, the technical requirements, a short cash-and-QRIS walkthrough, and a plain account of what was verified and what was intentionally left out.
