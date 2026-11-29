# R6 — Market & Regulatory Research for "DREAM DEV Universal POS & ERP" (Phase Zero input)

_Research date: 2026-11-27. Markets: Uzbekistan (UZ) and Kyrgyzstan (KG) primary, Kazakhstan (KZ) secondary._
_Repo baseline: DreamPOS, schema v7 (`lib/core/db/tables.dart`), decisions D-001…D-026._

## 0. Method and how to read this report

- I used web search and page fetches (25+ sources: tax-authority pages, lex.uz, Big-4 tax summaries, specialist accounting media, vendor pricing pages). Every fact below carries one of these tags:
  - **[V]** = confirmed on the cited page (official source, a law text, a Big-4 tax summary, or a vendor's own pricing/feature page).
  - **[S]** = secondary source only (news or accounting media, a vendor blog, a search snippet) and not checked against the primary act. Treat it as likely but unconfirmed.
  - **[A]** = my assumption or inference, not taken from a source. It needs checking.
- Caveat: pages were read through an automated summariser, not reviewed by a lawyer. Several primary acts (PKM-943 annexes, the Uzbek retail rules appendix, the KG Digital Code) are paywalled or too long to read in full. Before building the fiscal or marking modules, a local tax consultant should confirm the parts marked **[S]**.
- DreamPOS status labels in §A4 and §C: **IMPLEMENTED / PARTIAL / MISSING**. They come from reading `lib/core/db/tables.dart` and grepping `lib/` (file:line refs given).

---

## Executive summary (most important facts)

1. **UZ fiscalization is mandatory, and DreamPOS cannot fiscalize on its own.** Only devices or software listed in the State Register of online-KKM / virtual cash registers may be used. Each one needs a fiscal module (FM) issued through the fiscal data operator (OFD). The legal basis is UP-5813 (06.09.2019) and PKM-943 (23.11.2019). The fastest route is to integrate with a registered cloud or virtual register (UzKassa, EposKassa/E-POS, Multikassa, Rahmat). Getting DreamPOS registered as its own virtual register is the long route. **[V/S]** DreamPOS today: MISSING (D-014).
2. **Each UZ receipt line needs an IKPU (MXIK) code and a package code.** A GS1 barcode and a marking code are also required where they apply. IKPU has been mandatory since 1 Jan 2022. From **11 Dec 2026**, 84 generic IKPU codes for marked goods stop working. **[V/S]** DreamPOS `Products` has no IKPU or package-code fields: MISSING.
3. **UZ "Asl Belgisi" marking now runs in a permissive (blocking) mode.** Since **1 Mar 2026** the online register checks every marking code (authenticity, and whether it was already sold or has expired) in Asl Belgisi before it issues the receipt, and blocks the sale if the check fails. This conflicts with DreamPOS's offline-first design for marked goods. Groups under marking: tobacco, alcohol, beer, household appliances, medicines and medical devices, water and soft drinks, batteries (from 1 Jan 2026), and agro-chemicals (from May 2026). Dietary supplements follow from 1 Jan 2028. **[V/S]**
4. **UZ taxes in 2026.** VAT is 12%. The threshold for the general regime rose to **12,000 BCU** (≈ UZS 4.94 bn at BCU 412,000, ≈ 5.28 bn at BCU 440,000 from 1 Sep 2026) on **1 Jun 2026** (PD-100). A new **optional 6% VAT on turnover** regime for trade, catering and services runs 1 Jun 2026 to 1 Jan 2030, with no input credit and 0% CIT. Turnover tax is 4% in general. So a store's tax regime must be configurable per legal entity. **[V]**
5. **UZ e-invoicing (e-faktura) is mandatory for B2B and B2G** (since 2020, PKM-522). Invoices go through my.soliq.uz or about 15 certified operators (Didox, Faktura.uz, e-invoice.uz, hujjat.uz, Paynet …). From 2026 every e-invoice gets an AI risk score. Wholesale features will need operator API integration. **[V/S]**
6. **UZ payments.** Legal entities must accept **UzQR** from **1 Jul 2026** (UP-246); the merchant fee is 0.65%. Payme, Click and Uzum QR codes may stay. Who fiscalizes a static UzQR payment is still legally unclear. **[V/S]**
7. **UZ data localization was relaxed in March 2026.** Under the amended Law on Personal Data, only biometric data, genetic data and telecom subscriber data must stay on servers in Uzbekistan. Other personal data may be stored abroad in "adequate" countries; a Cabinet resolution of 29 Jul 2026 lists 49 of them, **including Germany**. DreamPOS's Firestore `europe-west3` (Frankfurt, D-026) is therefore *probably* acceptable for UZ customer data. **[V]** + **[A]** (needs legal confirmation). **KZ still requires local storage** (Art. 12, Law 94-V), so a KZ tenant cannot use Frankfurt. **[S]**
8. **Return and exchange periods differ by country.** UZ: 10 days (Art. 18, Law 221-I). KG: 14 days excluding the purchase day (Art. 24). KZ: 14 calendar days (Art. 30). Each country also has a government list of goods that cannot be returned. **[V/S]** DreamPOS has `return_days` (D-009) but no per-category "non-returnable" flag: PARTIAL.
9. **UZ installments are regulated from 1 Jan 2027.** Limits: at most 250 BCU and 12 months. Fees and penalties may not exceed half of the instalment amount per year, and early repayment is free. Agreements of 3 BCU or more must be reported to the credit bureau. A retailer must register with the Central Bank if its quarterly turnover exceeds 500 m sum **and** at least 50% of sales are in instalments. **[S]** DreamPOS has customer debt plus `dueDate` only, with no schedules: PARTIAL.
10. **KG.** ККМ is required for trade under the simplified and general regimes. **Fiscal software (ФПО)** integrated with the accounting system is being made mandatory for shops, cafés, hotels, pharmacies and others in six phases until 1 Feb 2029 (CM Res. 737, 04.11.2026). Marking codes on receipts and prepayment/credit receipt types are postponed to **1 Jul 2027** (CM Res. 639). VAT 12%, sales tax 1–5%. **[V/S]**
11. **KZ.** The new Tax Code applies from 1 Jan 2026. VAT is **16%** (5% medicine, 10% printing), and the VAT threshold is 10,000 MRP = 43.25 m KZT. Online KKM must use OFD protocol 2.0.3, which adds a mandatory NTIN field. Offline operation is capped at 72 h, and a missing marking code on a receipt is a violation since 19 Jan 2026. **[V/S]**
12. **Competitors.** BILLZ is the local leader: 299k / 499k / 999k UZS per month; users 10 / 20 / not stated; locations 3 / 5 / unlimited (Pro limits inferred); +179k UZS per extra location; Payme, Click and Apelsin integrations; Telegram reports; owned by TBC Bank Group. MoySklad is the feature benchmark (serials, expiry, commission goods, Uzum connectors, CBU exchange rates, +700 RUB per add-on). Western products (Lightspeed, Square, Shopify) are the UX and analytics benchmark but have no local compliance. None of the sources showed one product that combines UZ fiscal compliance, marking, IMEI, an apparel matrix, installments **and** offline-first operation. That combination is DREAM DEV's opening. **[V/S]**

---

# PART A — Regulatory requirements

## A1. Uzbekistan

### A1.1 Online cash registers (онлайн-ККТ), virtual cash registers, fiscal modules, OFD

| Item | Fact | Tag / source |
|---|---|---|
| Legal basis | Presidential Decree **UP-5813 of 06.09.2019**, p.5 (receipt requisites). **Cabinet Resolution (PKM) No. 943 of 23.11.2019** contains: Annex 1 (Regulation on the use of online-KKM and virtual cash registers), Annex 1a (receipts issued through electronic payment organisations and marketplaces), and Annex 2 (technical requirements for online-KKM, virtual cash registers and fiscal modules). | [V] buxgalter.uz [1], [2] |
| Who | Entrepreneurs who take money from the public (cash or card) must use an online-KKM or a virtual cash register. They choose the model themselves from the State Register. | [V] gov.uz/soliq [3] |
| Registers | Only devices in the State Register are allowed. The Tax Committee keeps separate registers of online-KKM, virtual cash registers and technical service centres (ЦТО). | [S] search summary of gov.uz/soliq [3] |
| Non-conformity | Devices are not allowed if they fail to print codes from the Unified Electronic National Product Catalogue (IKPU) or cannot connect barcode and digital-marking scanners. Non-conforming models are first restricted from new registrations and then removed from the register. Other requirements mentioned: choosing the card type (corporate or personal) and printing receipt text in the state language. | [S] buxgalter.uz [4] |
| A receipt that fails even one requirement | Use of the register is prohibited (Annex 2, p.5, PKM-943). | [V] buxgalter.uz [2] |
| Fiscal module (FM) | Comes as a SAM card or USB key. Without it neither an online-KKM nor a virtual register works. It encrypts and signs receipts before they are sent. It is issued through the OFD, ГУП «Научно-информационный центр „Янги технологиялар"», and registered through the taxpayer's personal cabinet. | [S] buxgalter.uz 2019 [1]; search summary of norma.uz/buxgalter [5] |
| FM fee | 1 BCU per year paid to the OFD for the FM and its servicing. | [S] search snippet [5] |
| Virtual cash register | Software on an ordinary PC, laptop or tablet, plus an FM. Example: the Rahmat virtual register runs on Windows 7/10/11. | [S] [1], [6] |
| Data flow | Every receipt goes automatically to the OFD/GNK servers. A correct receipt QR code opens the electronic receipt on `ofd.soliq.uz`. If the Soliq app says a QR code has "no tax information", the receipt is non-compliant. | [S] buxgalter.uz [7] |
| Offline limit | The 2019 draft allowed **24 h** offline, after which the register is blocked until it sends its data. **The current limit was not found**, so it must be checked. | [S] (2019 draft) [1] |

**How third-party POS products fiscalize in UZ today (integration patterns):**
- **Paloma POS 2** [V] [8] supports two providers: **UzKassa** (cloud register: URL, cashier phone, password, register serial) and **EposKassa** (virtual register reached through the "E-POS Communicator" program on the till PC: URL, API token, company, address, TIN, receipt width). Every product and every modifier needs an **IKPU code and a package code**; a missing or mismatched pair makes EposKassa reject the whole receipt. Marking codes are scanned at sale and included on the receipt line. Unfiscalized receipts are marked "Not fiscalized" and resent about every 10 min. **The shift cannot be closed while fiscalization is pending.** Payment types are mapped to fiscal Cash/Card or "don't fiscalize", and fiscal and non-fiscal types cannot be mixed on one check. UzKassa does not carry cash in/out or X/Z reports; EposKassa carries X/Z.
- **EPOS API** [V] [9]: a REST call creates a fiscal receipt (items, payment, cashier). A refund (partial or full) references the original receipt ID. A status call returns the fiscal mark and a verification link. It is bundled with Click, Payme, Uzum, Humo and Uzcard. Auth is OAuth2 with IP allowlists and request signing.
- **Multikassa** (a virtual register in the state register, sold through Poster's marketplace) [S] [10]: $28 connection, $8/month service, plus $5/month for the Poster integration.
- **[A] Implication:** DREAM DEV needs a pluggable **fiscal adapter layer** (provider interface plus an outbound fiscal queue per register). DreamPOS's sync outbox pattern (D-025) is a natural template. Becoming its own registered virtual register is possible but requires state certification.

### A1.2 Mandatory receipt requisites (чек онлайн-ККТ)

Legal basis: UP-5813 p.5; PKM-943 Annex 1 p.7, Annex 2 p.3, Annex 1a pp.6–8 [V] [2]. Field groups named by buxgalter.uz [V] [2] (the full field list is paywalled):

- **Seller and device:** taxpayer name, INN (TIN), factory number of the online-KKM or serial number of the virtual register, the **unique FM number**, the **fiscal sign**, and a **QR code of at least 30×30 mm** (the 2019 draft list [S] [1]). Advance (аванс) and credit (кредит) receipts are exempt from the QR code and fiscal sign [S] [7].
- **Per line:** product name, **IKPU code**, unit of measure, **barcode (GS1)**, **digital marking code**, quantity, price, cost, discounts, VAT [V] [2]. IKPU, the GS1 barcode and the marking code became mandatory under **PKM No. 249 of 28.04.2021**; issuing receipts without IKPU has been banned since **1 Jan 2022**; codes are looked up at `tasnif.soliq.uz` [S] [7].
- **Totals:** VAT amount, total, **operation type (sale / return / advance / credit-installment)**, and **payment form (cash / card)** [V] [2].
- Special cases: goods sold under commission agreements, through a marketplace or through a payment app have their own receipt rules (Annex 1a) [V] [2].
- **New: from 11 Dec 2026**, 84 generic IKPU codes for goods subject to mandatory marking become inactive. Each marked product type must use its own specific IKPU in both **e-invoices and online-KKT receipts** (PKM No. 833 of 30.12.2020). Applications for a missing code go through tasnif.soliq.uz and are reviewed within 3 working days [V] [11].

### A1.3 Digital marking "Asl Belgisi" (CRPT Turon, DataMatrix)

**Mandatory product groups and dates** [V] gov.uz/soliq [12], unless tagged otherwise:

| Group | Mandatory since |
|---|---|
| Tobacco | 1 Jan 2021 |
| Alcohol | 1 Jan 2021 |
| Beer and beer drinks | 1 Apr 2021 |
| Household appliances (lamps under HS 8539/8540 **removed** by a resolution of 21 Oct 2025 [V] [13]) | 15 Apr 2022 |
| Medicines and medical devices | 1 Sep 2022 (medical devices: serialization 1 Feb 2025, aggregation 1 Nov 2025 [S] GTAI) |
| Water and soft drinks | 1 Mar 2024. Retailers must record disposal through the cash register from **1 Mar 2025** [S] [14]. Mandatory **traceability/aggregation in e-invoices** for domestic producers was postponed to **1 Apr 2027**; imports already require aggregated codes [S] [15] |
| Electric accumulators (HS 8507) | 1 Jan 2026 [V] [13] |
| Mineral fertilizers and plant-protection chemicals | May 2026 [S] [15] |
| Pilots from 1 Jul 2026: vegetable oils, vaccines, medical devices | pilot [S] [15] |
| Biologically active supplements (БАД) | 1 Jan 2028 [S] [15] |

**What the POS must do:**
- **At sale:** scan the 2D (DataMatrix) code of **each unit**. Since **1 Mar 2026** (Presidential decree No. 296 of 6 Oct 2025) the online-KKT checks the code's authenticity and expiry date in Asl Belgisi **before the receipt is generated**. Codes already used and goods past their expiry date are **blocked automatically** ("The product's shelf life has expired") [V] [16], [15]. Blocked goods must be written off after an inventory and a write-off act (account 9430) [V] [16].
- **The marking code is a mandatory receipt requisite** for marked goods (PKM-943 Annex 1) [S] [17].
- **At return:** the cashier must scan the marking code with the register's scanner **before** issuing the return receipt (Annex 1, ch. 6) [S] [18]. Medicines and medical devices of proper quality are on the "non-returnable" list and can be returned only if defective [S] [18].
- **Disposal:** a code sold to a final consumer leaves tracking automatically through the receipt. Other disposals need a write-off document (not yet in circulation) or a write-off notice (in circulation) [S] [18].
- **xTrace / ASL BELGISI 2.0 from 1 Dec 2025:** the first character of a package serial is fixed as "7". Transport package codes (КИТУ) must start with AI(00) and be exactly 20 digits (GS1 SSCC). Usage reports must carry codes, country, production date, batch and expiry date. Operation files are exchanged as .csv/.xlsx [V] [19].
- **HoReCa, from 1 Jun 2026:** draft beer and alcohol no longer need scanning; codes leave circulation when the supplier's e-invoice is confirmed [V] [15].
- **Fines:** under Tax Code Art. 227-1, a fine equal to **net revenue of the last reporting quarter** [S] [17]. Another source says repeat violations bring up to 20% of net quarterly revenue [S] [15]. The two sources conflict, so this must be checked.
- **[A]** The DataMatrix payload follows GS1 Application Identifiers: (01) GTIN, (21) serial, plus crypto-tail AIs such as (91)/(92)/(93), and possibly (17) expiry. The exact layout per group in Uzbekistan was not verified. The POS must store the **full code string per sold unit** on the sale line and on the return line.
- **[A] Architecture conflict:** a blocking online check before every receipt means marked goods **cannot be sold fully offline** unless the regulation allows an offline fallback. No source confirmed one, so this must be checked with CRPT Turon or a cloud-register provider.

### A1.4 Taxes relevant to POS receipts and configuration

| Item | Fact | Tag / source |
|---|---|---|
| VAT standard rate | **12%** (also on imports; exports are generally zero-rated) | [V] PwC [20] |
| Threshold for the general regime (VAT + CIT) | Since **1 Jun 2026**: **12,000 BCU**, up from UZS 1 bn (Presidential Decree **PD-100 of 26 May 2026**). That is 4.944 bn at BCU 412,000. BCU = 440,000 from 1 Sep 2026 per PwC, so 12,000 × 440,000 = **UZS 5.28 bn**. | [V] Roedl [21], PwC [20][22], kun.uz [23] |
| Optional simplified VAT | **6% of turnover**, valid 1 Jun 2026 to 1 Jan 2030, for retail and wholesale trade, catering and services. **No input VAT credit**, CIT 0%, and buyers can still claim credit on the e-invoices they receive. Opt in or out on `my3.soliq.uz`, effective the 1st of the following month. | [V] Roedl [21], PwC [20] |
| Turnover tax | General rate **4%** (range 0–25%), reported monthly. Available up to 12,000 BCU turnover. Importers, excise producers and fuel sellers are **not eligible**. E-commerce rate rose from 3% to 4% on 1 Jan 2026. | [V] PwC [22], EY [24] |
| 2026 penalties | UZS **5 m** for selling without the mandatory electronic payment systems and/or special QR codes; UZS **20 m** for using another taxpayer's QR codes. | [V] EY [24] |
| Excise changes in 2026 (affect cost of marked goods) | Sugar drinks UZS 500 / 515 / 535 per litre by sugar band (from 1 Apr 2026); chips UZS 15,000/kg; unified alcohol excise from 1 Jul 2026; tobacco +~7%. | [V] EY [24] |
| E-invoice risk scoring | From 1 Jan 2026 an AI system rates each e-invoice low, medium or high risk (Decree UP-153). High-risk invoices may be at most 10% of a taxpayer's invoices, and the buyer's input credit waits until the seller pays. | [V] PwC [20], EY [24] |

**[A] Implications:** the tax regime belongs to the **legal entity** (VAT payer 12%, simplified 6%, or turnover tax 4%), not to the store. One owner may run several legal entities with different regimes; MoySklad limits legal entities per plan (§B2). How VAT is shown on a receipt under the 6% regime was not found and needs checking.

### A1.5 B2B e-invoicing (ЭСФ / e-faktura)

- **Mandatory for B2B and B2G since 1 Jan 2020** under PKM No. 522 of 25.06.2019. It is a real-time clearance model [S] [25], [26].
- **Channels:** directly through the Tax Committee (SoliqOnline / my.soliq.uz) or through about 15 certified operators. The official list includes **ООО "Didox Tech" (didox.uz)**, **ООО "SPACE ONLINE GENESIS" (faktura.uz)**, e-invoice.uz, hujjat.uz, agent.paynet.uz, docs.1uz.uz and exdoc.uz. The operator is chosen in my.soliq.uz, and operators are linked by a roaming operator [V] gov.uz [27]; [S] [26].
- **Operator pricing (dated reviews):** Didox is free up to 10 outgoing documents per month, then 350–800 sum per document. Faktura.uz "Premium" costs 300 sum per e-invoice above 1,000 per month [S] buxgalter.uz [28].
- **Format:** sources disagree. One says XML (e-Faktura schema), another says a national JSON standard; Peppol/EN 16931 is not used [S] [25], [26]. Check against operator API documentation.
- **From 2026:** self-employed people selling goods or services must also issue e-invoices [V] EY [24].
- Marked goods moving B2B are reflected in e-invoices (aggregated codes); this becomes mandatory for water and soft drinks from 1 Apr 2027 [S] [15].
- **[A]** A retail POS does **not** issue e-invoices to individual buyers (they get a fiscal receipt), but **wholesale sales to legal entities and incoming supplier invoices** go through e-faktura. A complete ERP should import incoming e-invoices as draft goods receipts and export outgoing wholesale invoices through an operator API.

### A1.6 Payments landscape (affects POS payment methods)

- **UzQR, mandatory from 1 Jul 2026:** legal entities in trade and services must accept payments through the single UzQR code (Decree **UP-246 of 10.12.2025**, p.3). Connection through a bank is free and the code must be displayed at the till. Merchant fee is **0.65%**: acquiring bank 0.10%, operator MUNIS 0.20%, payment initiator 0.15%, payer's bank 0.05%, Uzcard/Humo 0.15%. Card terminals and cash acceptance remain mandatory. Payme, Click, TezQR and Uzum QR codes **may remain** (Central Bank statement). Individual entrepreneurs and self-employed people must use a special QR from 1 Jan 2026 (e.g. Paynet Xolis); the fine is 5 m sum without it and 20 m sum for using someone else's [V] kun.uz [29].
- **Fiscalization of QR payments:** an expert analysis argues that a **static** QR tied to one IKPU is fiscalized by the payment system, a **dynamic** QR generated by the register is fiscalized by the register, and the bank's unified UzQR is static and not fiscalized. The merchant cannot capture the RRN, and point 7 of Annex 1 to PKM-943 does not list this payment type. The author recommends waiting for official Tax Committee guidance [S] buxgalter.uz [30].
- **Precedent:** in Nov 2022 Payme, Click and Apelsin halted QR payments because the Tax Committee required every payment to be fiscalized [S] kun.uz [31].
- Fiscal providers bundle payments: EPOS lists Click, Payme, Uzum, Humo and Uzcard [V] [9]. BILLZ lists Payme, Click and Apelsin [V] [43].

### A1.7 Data localization (personal data)

- **Original rule:** Art. 27-1 of the Law "On Personal Data", in force since 2021, required personal data of Uzbek citizens to be collected and stored on technical means located in Uzbekistan and registered in a state register [S] [32].
- **2026 amendment:** the Legislative Chamber passed it in Jan 2026 and the Senate in Feb 2026; the President **signed it on 26 Mar 2026**, effective on publication (reported as Law No. 1125, text at lex.uz/docs/8099215 [S]). Domestic storage is now mandatory **only for biometric data, genetic data, and subscriber data of telecom operators**. Other personal data may be stored and processed abroad if at least one of these holds: (1) the country is recognised as adequate; (2) standard contractual clauses or binding corporate rules are used; (3) the operator follows listed international standards [V] kun.uz [33], daryo.uz [34].
- **Cabinet resolution of 29 Jul 2026:** **49 countries** for simplified transfer, including the USA, UK, Canada, Japan, South Korea, Singapore, Russia, **Germany**, France, Italy, Spain, the Netherlands, Switzerland, the Nordics, Brazil, Argentina, Israel and New Zealand. Breaches must be notified **within 24 h**, with a report within **72 h** [V] kun.uz [35].
- **[A] Implication:** DreamPOS keeps customer name, phone, birthday and debt in Firestore `europe-west3` (Frankfurt), per D-026. Germany is on the list, so this is *likely* allowed for UZ tenants, but legal sign-off is needed. Never store biometrics, such as face or fingerprint login for staff, in the cloud for UZ tenants. Whether the operator must still register its personal-data database in a state registry after the amendment was not verified.

### A1.8 Consumer returns and exchanges (UZ)

Law "On Protection of Consumer Rights" **No. 221-I of 26.04.1996** [V] lex.uz [36]:
- **Art. 18:** a consumer may **exchange non-food goods of proper quality within 10 days** of purchase at the seller where they were bought. If no analogue is available, the consumer gets a **refund**. Conditions: the item is unused and undamaged, comes with its packaging, keeps its consumer properties, and the purchase can be proven. The refund goes back **in the form of the original payment** unless agreed otherwise.
- **Art. 13:** defects may be claimed within the warranty or shelf life; if neither exists, within **6 months** (2 years for real estate). Claims require a cash or goods receipt, plus a technical passport for goods with a warranty.
- **Art. 14:** replacement within **7 days** (20 days if the seller needs a quality check). **Art. 15:** warranty repair within **20 days** by the seller or **10 days** by the manufacturer.
- **Art. 10:** a cash or goods receipt must be issued on every sale.
- **Non-returnable list:** Appendix 1 to the **Rules of Retail Trade (PKM No. 75 of 13.02.2003)** lists non-food goods of proper quality that cannot be returned or exchanged; it includes medicines and medical devices [S] [18]. Rules p.20: price tags must show name, grade or model, and price per unit of weight or measure. Rules pp.21–23: a register receipt is required, and jewellery and furs also need a goods receipt [V] lex.uz [37].

### A1.9 Installment (рассрочка / nasiya) practice and regulation (UZ)

- **Market:** in 2023 POS financing was worth $450–500 m, with **Uzum Nasiya and Alif Nasiya holding about two-thirds** [S] KPMG via search [38]. The instalment loan portfolio was **8.5 trn sum on 1 Jan 2025** [S] Kursiv [38]. Clients of BILLZ get access to **Payme Nasiya** and TBC credit [S] [44].
- **New regime from 1 Jan 2027** (presidential resolution, Aug 2026) [S] UzDaily [39]:
  - Instalment operators: banks and microfinance organisations join by notification. Other legal entities must **register with the Central Bank** and be entered in its register.
  - A **retailer of consumer goods** (not a manufacturer) must register if **quarterly turnover > 500 m sum AND instalments ≥ 50%** of that turnover. The procedure for determining who is covered is due by 1 Dec 2026.
  - **Max 250 BCU per agreement** (≈ 103–110 m sum) and **max 12 months**; longer agreements count as consumer credit.
  - Fees, penalties and other charges beyond the principal **may not exceed half the instalment amount over one year**. **Commissions and markups must be shown separately.** **Early repayment is free.** Real estate and restricted goods are excluded.
  - From 1 Jan 2027, goods-credit providers must report agreements of **≥ 3 BCU to credit bureaus**.
- The Central Bank's draft code of ethics (Jan 2026) proposes: minimum age 18; KYC data (full name, date of birth, PINFL, phone, address, citizenship); an initial limit of 2 m sum; DTI ≤ 50% to raise the limit; no compound interest on overdue amounts [S] kun.uz [40].
- **Fiscal receipts:** "credit/installment" and "advance" are distinct receipt operation types [V] [2]. **[A]** For an in-house instalment sale the register probably issues a credit receipt at handover, and each later payment is recorded separately. The exact sequence must be checked with a fiscal provider.

## A2. Kyrgyzstan

| Topic | Fact | Tag / source |
|---|---|---|
| Who must use ККМ | Taxpayers under the **simplified and general** regimes doing trade. **Exempt:** patent holders and businesses in special-regime zones (GNS clarification, Oct 2025). | [V] 24.kg [41] |
| Online transfer | New-standard ККМ send data to GNS online. Software ККМ with a fiscal module exist (e.g. «О!Касса»). | [S] kaktus.media [42] |
| Registry (1 Aug 2026) | 144,370 ККМ registered, **38 models**, **29 service centres**. | [S] search summary of 24.kg [45] |
| Postponements (CM Res. **No. 639 of 25 Sep 2026**) | «Предоплата (аванс)» and «постоплата (кредит)» operations through ККМ: 1 Jul 2025 → **1 Jul 2027**. **Marking codes on receipts with real-time transfer to GNS:** 1 Apr 2026 → **1 Jul 2027**. A goods-accounting control deadline also moved to 1 Jul 2027. GNS may connect remotely to business **video cameras** during tax-post or inventory procedures, or install its own. | [V] economist.kg [46] |
| **Fiscal software (ФПО)**, CM Res. **No. 737 of 4 Nov 2026** | Covers catering, hotels, bathhouses and saunas, filling stations, medical organisations and **shops**. Six phases until **1 Feb 2029**; phase 1 is dated "from 1 Aug 2026" for some categories in Bishkek, Osh and Manas, as reported. The software must record sales automatically, generate fiscal receipts and **send settlement data to GNS directly from the enterprise's accounting system**. Pilot since Sep 2025: more than 1,300 entrepreneurs at more than 2,000 facilities. | [V] economist.kg [47] |
| ЭСФ (e-invoice) | Issued by the seller and confirmed online by the buyer. **Exempt:** simplified-regime taxpayers with income ≤ 15 m som per year; patent holders selling to individuals; farmers selling their own produce; 0.5% single-tax payers in special zones. A buyer purchasing from an exempt seller must file an «Электронный документ на внесение данных о товарах» (fine 5% of goods value), except for alcohol, tobacco, medicines and some other groups. | [V] 24.kg [41] |
| ЭТТН (e-waybill) | Required for oil products, alcohol and tobacco regardless of tax regime; **medicines and medical devices from 2027**. | [V] 24.kg [41] |
| EAEU traceability | Since 1 Sep 2026 for refrigerators and freezers, washing machines, TVs and monitors. Sellers had to enter stock balances by **1 Oct 2026** in cabinet.salyk.kg → «ЭСФ 2.0» → «Оприходование». | [V] 24.kg [48] |
| Marking | Bottled water (HS 2201) needs control-accounting marks from 1 Jan 2026; selling unmarked remaining stock is banned from 1 Jul 2026. | [V] 24.kg [49] |
| VAT | **12%** (data as of June 2026). Sales tax **1–5%**. The simplified regime (0–8% on revenue) replaces profit tax, VAT and sales tax; a patent replaces the same taxes. | [V] invest.gov.kg [50] |
| Recent rates | Law of 31 Jul 2025: sales tax on goods sold to single-tax or patent payers is **2% cash / 1% non-cash**; the 0.1% and 1% single-tax rates were abolished. Dec 2025: single-tax threshold raised to **50 m som**, trade patents reinstated. | [S] PwC significant developments via search [51]; economist.kg [52] |
| VAT registration threshold | 30 m som (raised from 8 m som by the 2022 Tax Code). **Not re-verified for 2026.** | [S] economist.kg 2021 [53] |
| Returns (Law on Consumer Protection) | **Art. 24:** exchange of non-food goods of proper quality within **14 days, not counting the purchase day**, or a refund paid **immediately, or within 7 days at most**. Conditions: unused, commercial appearance kept, seals and tags intact, receipt or other proof. The non-exchangeable list is set by **CM Res. No. 313 of 13 Jun 2024**. **Art. 24-1** (online sales): 14 days after receipt, or 3 months if the return terms were not given in writing; refund within 21 days of the request or 14 days of receiving the goods. | [V] economist.kg [54] |
| Personal data | The **Digital Code** has been in force since 5 Feb 2026 and replaces the 2008 law. Administrative fines have applied since 23 Nov 2025, including for processing without registration. **No explicit localization requirement was found.** | [S] ICNL [55], 24.kg [56] |

**[A] Implication for KG:** the ФПО model ("fiscal receipts straight from the accounting system") fits a POS/ERP well, but DREAM DEV would need GNS certification or integration with a certified ФПО or software-ККМ provider. Keep the KG fiscal adapter separate from UZ: different authority, different receipt types, and marking from 2027.

## A3. Kazakhstan (secondary market)

| Topic | Fact | Tag / source |
|---|---|---|
| New Tax Code | Effective **1 Jan 2026** (Code No. 214-VIII of 18 Jul 2025 [S]). **VAT 16%**, with reduced **5%** (medicine) and **10%** (printing). VAT threshold **10,000 MRP = 43.25 m KZT** (MRP 4,325). | [V] uchet.kz [57] |
| Simplified declaration | 4%, adjustable by ±50% by local maslikhats. | [S] search summary [58] |
| Online KKM obligation | Tax Code **Art. 110**: every monetary settlement (cash, card, mobile) goes through a KKM with data transfer, regardless of regime or turnover; eight exempt categories. Art. 111 covers registration, OFD and TIS. | [S] uppersetup [59] |
| OFD and protocol | Ten OFDs (KGD notice of 19 Sep 2025: Kazakhtelecom, Transtelecom, Kar-Tel, Kaspi Bank, …). **Protocol 2.0.3** adds a mandatory product-code field (**NTIN**); 2.0.2 was switched off on 17 Nov 2025. | [S] [59] |
| Timing rules | Offline at most **72 h**; OFD forwards to the tax authority within 15 min; a shift lasts at most 24 h. | [S] [59] |
| Receipt requisites | 16 items (p.56, Order 626): name, IIN/BIN, KKM serial and registration number, receipt number, price, total, date and time, **fiscal attribute**, OFD name and verification URL, barcode, NTIN catalogue name, quantity and unit, address, VAT rate and amount for VAT payers, and marking identifiers. | [S] [59] |
| Marking | Since **19 Jan 2026** (Administrative Code Art. 284 amendments), a receipt without the marking code of a marked product is a violation. Groups include medicines, tobacco, shoes, motor oils (from 1 Feb 2026) and beer (from 1 Feb 2026). | [S] astanahub [60] |
| Returns | **14 calendar days** for non-food goods of proper quality (Art. 30). Mobile phones have been excluded since Apr 2019. | [S] adilet/nur.kz [61] |
| Personal data | **Art. 12 of Law 94-V**: personal data must be stored in a database located **in Kazakhstan**. | [S] uppersetup, AmCham [62] |

**[A] Implication:** a KZ tenant needs an in-country data plane, so Firebase `europe-west3` cannot serve KZ tenants. The SaaS architecture must support **per-tenant data residency**.

## A4. Regulatory requirements vs. current DreamPOS (status)

| Requirement | DreamPOS status | Evidence |
|---|---|---|
| Fiscal receipt through a registered register/FM (UZ), ККМ/ФПО (KG), online KKM (KZ) | **MISSING** (by owner decision D-014) | `DECISIONS.md` D-014; `lib/features/settings/sections/devices_section.dart:279` prints a "not fiscal" notice (`settingsNotFiscal`) |
| IKPU and package code per product; NTIN (KZ) | **MISSING** | `Products` has only name, sku, barcode, unit, price, costPrice, wholesalePrice, vatPercent … (`lib/core/db/tables.dart:72-91`) |
| Marking code per sold or returned unit | **MISSING** | `SaleItems` (`tables.dart:294-306`) and `ReturnItems` (`tables.dart:333-339`) have no code column |
| Receipt operation types: advance, credit | **MISSING** | `Sales.status` is completed / voided / partially_returned / returned / held (`tables.dart:269`) |
| Per-item VAT, prices include VAT | **IMPLEMENTED** | `Products.vatPercent` (`tables.dart:81`), `SaleItems.vatPercent` (`tables.dart:304`), D-008 |
| Tax regime per legal entity (VAT 12% / 6% simplified / turnover tax; KZ 16%) | **MISSING** (single store, single default VAT setting) | PROJECT_STATUS "НДС по умолчанию" |
| Configurable return period | **IMPLEMENTED** (one value) | `return_days` setting, D-009 |
| Country defaults (UZ 10 / KG 14 / KZ 14) and non-returnable categories | **MISSING** | `Categories` has no flag (`tables.dart:64-69`) |
| Refund in the original payment form | **PARTIAL**: `Returns.refundMethod` is free choice | `tables.dart:328` |
| Expiry blocking at sale (UZ permissive mode) | **MISSING**: no batch or expiry entities | No batch/expiry table in `tables.dart` |
| Instalment schedules, separate markup, caps, credit-bureau export | **PARTIAL**: debt sale plus ledger with `dueDate`, debt limit | `Customers.debtBalance/debtLimit` (`tables.dart:120-121`), `CustomerLedger.dueDate` (`tables.dart:142`) |
| E-invoice (e-faktura / ЭСФ) | **MISSING** | none found |
| Data residency per tenant | **PARTIAL**: one Firebase project in `europe-west3` | D-026 |

---

# PART B — Competitor feature sets

Rows are tagged [V] when taken from the vendor's own pricing or feature page and fetched on 2026-11-27.

## B1. BILLZ (Uzbekistan; cloud retail SaaS)

- **Ownership and scale:** TBC Bank Group bought a controlling stake in 2025, reportedly for $12 m. About 4,000–5,000 retail clients, mostly in UZ, plus KZ, KG, TJ, Georgia and Azerbaijan. Clients get TBC credit and **Payme Nasiya** instalments [S] [44].
- **Pricing (UZS per month, monthly billing)** [V] billz.io/prices [43]:

| Plan | Price | Users | Customers | Locations | Modules |
|---|---|---|---|---|---|
| Start | 299,000 | ≤ 10 | ≤ 5,000 | ≤ 3 | basic |
| Advanced | 499,000 | ≤ 20 | ≤ 25,000 | ≤ 5 | advanced |
| Pro | 999,000 | not stated | not stated | shown as unlimited | all |

  Extra location +179,000 per month. **20% off for annual payment.** 7-day free trial. Chains of 10+ locations are priced individually. No SKU or register limits are stated. "Rental, not sale": the fee includes support, training and updates.
- **Modules** [V] billz.io [43]: inventory; CRM (preferences, loyalty, **cashback**); POS (cashier product search, **returns and exchanges**, **shift closing**); reports (products, stores, sellers, finances); **Telegram bot sends sales, cash and top-product reports to managers**; marketing (gift certificates, segmentation by purchases, personal offers, named SMS campaigns); finance (cash expenses, cash flow, **P&L per store**); **BILLZ Lite**; services (setup, catalogue entry, hardware connection, staff training, **data migration from other programs**); public API (docs.billz.io, OpenAPI 3.0.3).
- **Store types advertised:** clothing, shoes, grocery, hardware, cosmetics, accessories, electronics, home goods [V] [43].
- **Integrations** [V] [43]: stock sync with an online store and a **Telegram bot**, **UDS** loyalty, **Payme, Click, Apelsin**.
- **Offline:** the BILLZ 2.0 Desktop app works without internet and syncs when the connection returns [S] App Store [63].
- **Not found:** fiscalization method, size/colour matrix, IMEI tracking, multi-currency. Their absence on the pages does not prove BILLZ lacks them [A].

## B2. MoySklad (МойСклад; RU cloud, widely used in UZ/KZ/KG)

- **Pricing (RUB per month; annual / monthly billing)** [V] moysklad.ru/subscription [64]: **Free** 0; **Старт** 495 (annual only); **Базовый** 1,120 / 1,400; **Проф** 3,280 / 4,100; **Корп** 7,840 / 9,800. Legal entities: 1 / 1 / 2 / 10 / unlimited. The Free plan allows 5 employees, 50 MB, and 100 products, counterparties and documents. Paid plans have a 14-day trial. New tariffs started 1 Jul 2026 [S] [65].
- **Add-ons (RUB per month)** [V] [64]: extra employee 700; extra **point of sale** 700; extra online-sales channel 700; 1 GB storage 700; **CRM 700**; **Marking 700**; Production 1,400; Finance 1,400; Automation scenarios 1,400; Extended bonus programme 1,400. Custom templates and an online store need Базовый or higher; per-user permissions need Проф or higher.
- **Features** [V] moysklad.ru/vozmozhnosti [66] and solution pages [67]: cash register app for **Windows and Android that works offline**; **series and expiry tracking** (accept, ship, move and return a given series; sell earliest expiry first, write off expired goods); batches, customs declarations (ГТД), **characteristics (modifications)**, packages; **own and commission goods**; **reservation**; transfers between legal entities; smartphone inventory without stopping sales; write-offs; tech cards (recipes, BOM); order-forms (заказ-наряды) for services and repair; CRM (tasks, funnels, mailings); loyalty; **open API**; **Excel import**; electronic document exchange (ЭДО) and e-waybills; payment calendar, P&L, cash-flow statement; Ozon and Wildberries connectors; **clothing-store size/colour** program; **electronics store with serial numbers** [V] llms.txt [67].
- **Uzbekistan apps** [V] [68]: **F-Kassa** (UZ register with several cards or terminals in one receipt, plus debts), **Uzum Market connectors** (Zoomselling, UzumSync by SellerMind), **Eskiz SMS**, **E-DOCS** (UZ document exchange), **CBU exchange-rate** updater.

## B3. Poster (HoReCa-first, also retail)

- **Pricing (USD per month; discounted / list)** [V] joinposter.com/en/pricing [69]: **Mini** $26 / $29 (100 products), **Business** $44 / $49 (300; adds modifiers, promotions, delivery, **payroll calculation**, waiter app, KDS), **Pro** $62 / $69 (1,500; reservations, advanced access control). **One register included; extra register $19.** An extra location is billed at the plan rate. 15-day trial. Owner app "Poster Boss" is free. Retail plans are advertised "from $19–26/month" [V] [70].
- **Retail features** [V] [70]: sizes, colours and SKUs; **scales pass weight to the register; sell by weight or unit**; real-time stock, stock takes, **transfers between locations**; purchase orders and **supplier account settlement**; customer cards, loyalty, promotions; reports by receipt, customer, cashier, tax and payment method; profitability by product and **cost of discounts**; multi-store with **per-location price-edit restrictions**; **offline mode**.
- **UZ fiscalization** via the Multikassa app ($28 + $8/month + $5/month) [S] [10]; **Kaspi POS** integration in KZ [S] [71].

## B4. 1C:Розница (on-prem / cloud, RU, with local UZ/KZ partner editions)

- Current release 3.0.14.x [V] v8.1c.ru/retail [72]. Sections: Products and prices, connected hardware, **cashier workplace**, sales, online sales, marketing, purchasing, e-waybills, warehouse, **marking**, money, personnel, BI, data exchange. Mobile apps: mobile client, **1С:Кладовщик** (storekeeper), **1С:Заказы** (orders). Online kassa and scanner, marketplaces and social sales, document exchange; works stand-alone or with other 1C products.
- ITS documentation for 3.0 has chapters on **serial tracking**, **batches**, **product kits (наборы номенклатуры)**, **automatic discounts and markups**, and **minimum selling prices**. **Commission trade** appears in the 2.3 table of contents [S] its.1c.ru [73].
- **Price (RU):** ПРОФ 23,000 RUB, Базовая 4,900 RUB (one reseller, undated) [S] [74]. UZ-edition pricing was not found.
- **[A]** 1C is the de-facto standard for accountants, so **import and export with 1C** (catalogue, counterparties, documents) is a selling point in UZ and KZ.

## B5. Loyverse (free POS)

- **Free** [V] loyverse.com/pricing [75]: POS on phone, tablet or POS device; sales analytics for the **last 31 days**; essential inventory with components and low-stock alerts; loyalty; customer display; kitchen display; **multi-store**; integrations.
- **Paid add-ons (USD):** unlimited sales history $5 per store per month; **employee management $5 per employee per month**; **advanced inventory $25 per store per month** (purchase orders, transfers). Annual billing gives 2 months free; 14-day trials.

## B6. Lightspeed Retail (X-Series; Western mid-market)

- **Pricing** [V] [76]: **Basic $89, Core $149, Plus $289 per month**, each with 1 register; card-present rate 1.5%; up to 18% off annually. AI document import is an add-on, included in Plus. All plans: API, workflows, **custom user roles**, SSO.
- **Features** [V] [77]: **multi-variant products**; **special orders** for out-of-stock items that roll into purchase orders; **lay-bys**; **service and work orders** for repairs and alterations; automatic reorder points; NuORDER brand catalogues; **transfers**; **SKU and barcode label printing** (Dymo); **on-account sales with per-customer limits**; tiered and points loyalty; gift cards; Insights analytics; built-in e-commerce; **unlimited outlets and registers**; role-based permissions; **offline mode**. Serial numbers track a unit from receipt to sale, repair and refund and can be exported to CSV [S] help center [78].

## B7. Square for Retail

- **Pricing (US)** [V] [79]: **Free $0, Plus $49, Premium $149 per location per month**. In-person processing 2.6% + 15¢ / 2.5% + 15¢ / 2.4% + 15¢; online 3.3% + 30¢ / 2.9% + 30¢ / 2.9% + 30¢. Square Pro has custom pricing above $250k per year in processing.
- **Plus:** inventory and stock intake, **vendor and PO management** (a vendor-specific item library with unit cost per variant), COGS and inventory reports, **barcode labels**, transfers between locations. **Premium:** **cross-location returns and fulfilment**, transfer orders, 24/7 phone support. A PO holds up to 500 items [V/S] [79], [80].

## B8. Shopify POS

- **POS Pro: $89 per location per month (annual).** On top of a Shopify plan: Basic $27, Grow $72, Advanced $399, Plus $2,300 per month (3-year term) [V] [81].
- **POS Pro features:** staff roles and permissions, unlimited staff, inventory counts, **purchase orders**, low-stock alerts, rich customer profiles, loyalty insights, **returns and exchanges at any location**, retail reports, omnichannel with in-store pickup. Without Pro, returns only work at the original location [V] [81].
- **Gaps:** no native serial/IMEI tracking (merchant thread, 2025; third-party apps such as Serializer); **layaway only through apps** (e.g. "Layaway: Reserve & Deposit", $17/month) [S] [82].

## B9. Other regional players to know

UzKassa (cloud register), E-POS / EposKassa and the EPOS API, Multikassa, Rahmat (virtual registers, UZ); Paloma POS; F-Kassa (MoySklad app, UZ); «О!Касса» (software ККМ, KG); Kaspi POS and Webkassa (KZ). These are **integration partners as much as competitors** [V/S] [8]–[10], [42], [60].

## B10. Comparison matrix (features stated by the vendor's own pages: ✔ = stated, ~ = partial or via apps, ? = not found)

| Capability | BILLZ | MoySklad | Poster | 1C:Розница | Loyverse | Lightspeed | Square | Shopify POS | DreamPOS now |
|---|---|---|---|---|---|---|---|---|---|
| Offline selling | ✔ (2.0 desktop) | ✔ | ✔ | ✔ (on-prem) | ? | ✔ | ? | ? | ✔ (core design) |
| Variants / size-colour matrix | ? | ✔ | ✔ | ✔ (characteristics) [A] | ? | ✔ | ✔ (variants) | ✔ | MISSING |
| Serial / IMEI | ? | ✔ | ? | ✔ | ? | ✔ | ? | ~ (apps) | PARTIAL (warranty claim only) |
| Weighted goods / scales | ? | ✔ | ✔ | ✔ [A] | ? | ? | ? | ? | PARTIAL (decimal qty, no scale barcode) |
| Batches / expiry | ? | ✔ | ? | ✔ (batches) | ? | ? | ? | ? | MISSING |
| Marking | ? | ✔ (+700 RUB) | ? | ✔ | ? | n/a | n/a | n/a | MISSING |
| Commission goods | ? | ✔ | ? | ✔ (2.3) | ? | ? | ? | ? | MISSING |
| Kits / bundles | ? | ✔ | ✔ (tech cards) | ✔ (kits) | ✔ (components) | ? | ? | ? | MISSING |
| Special orders / layaway / reservations | ? | ✔ (reserve) | ✔ (table reservations) | ? | ? | ✔ | ? | ~ (apps) | PARTIAL (held/parked receipts only) |
| Repair / work orders | ? | ✔ | ? | ? | ? | ✔ | ? | ? | PARTIAL (warranty claims) |
| Purchase orders | ? | ✔ | ✔ | ✔ | ✔ (add-on) | ✔ | ✔ | ✔ | IMPLEMENTED |
| Transfers between locations | ? | ✔ | ✔ | ✔ | ✔ (add-on) | ✔ | ✔ | ✔ | MISSING (no warehouse entity) |
| Customer credit / on-account | ? | ? | ? | ? | ? | ✔ (limits) | ? | ? | IMPLEMENTED (debt + limit) |
| Payroll / commission | ? | ? | ✔ (payroll) | ✔ (personnel) | ✔ (employee add-on) | ? | ✔ (payroll) | ? | PARTIAL (commission %) |
| Telegram owner reports | ✔ | ? | ? | ? | ? | ? | ? | ? | MISSING |
| UZ payments (Payme/Click/Uzum) | ✔ (Payme, Click, Apelsin) | ~ (F-Kassa) | ? | ? | ? | n/a | n/a | n/a | MISSING (manual entry) |
| Marketplace (Uzum) | ? | ✔ (apps) | ? | ✔ | ? | ✔ (generic) | ? | ✔ | MISSING |
| Open API | ✔ | ✔ | ✔ [A] | ✔ | ✔ [A] | ✔ | ✔ | ✔ | MISSING |
| Custom roles | ? | ✔ (Проф+) | ✔ (Pro) | ✔ [A] | ? | ✔ | ? | ✔ | MISSING (fixed 5 roles) |
| Price per location / limits basis | locations, users, customers | points of sale, users, legal entities | registers, locations, products | licence per seat [A] | stores, employees | registers | locations | locations | n/a |

**Pricing-model takeaway** [A]: regional SaaS charges per **location** (BILLZ +179k UZS) or per **point of sale and user** (MoySklad +700 RUB each), sells module add-ons (marking, CRM, production) on top, and caps the customer base (BILLZ 5k / 25k). That supports the planned DREAM DEV "tariffs / limits" engine: limits on branches, registers, users, SKUs, customers and documents, plus paid modules.

**Cashier-speed UX patterns seen** [V/S]: product search for cashiers, returns and shift closing in one flow (BILLZ); weight from the scale straight into the register (Poster); several cards or terminals in one receipt (F-Kassa); one-call fiscal receipts with automatic retry and a shift-close guard (Paloma/EPOS); offline continuation everywhere. DreamPOS already has hotkeys, parked receipts, quick-change notes, a `qty*code` multiplier (`pos_actions.dart:93-119`) and cash rounding (D-015).

**Owner analytics seen** [V]: P&L per store and Telegram report push (BILLZ); P&L, cash-flow statement and payment calendar (MoySklad); profitability by product and discount cost, plus the free Boss app (Poster); Insights (Lightspeed); COGS reports (Square). DreamPOS has ABC, forecast, "AI insights" and a dashboard (PROJECT_STATUS), but no remote owner channel.

---

# PART C — Consolidated "commonly missed" features for a complete commercial POS/ERP

Format: **feature**: why it matters, with source where one exists. **DreamPOS status** is given with evidence.

### C1. Compliance and fiscal
1. **Fiscal adapter layer** (UZ cloud or virtual register, KG ФПО/ККМ, KZ OFD). It needs a per-register fiscal queue, a "not fiscalized" state with retry, a shift-close guard, mapping of payment types to fiscal forms, and support for refunds that reference the original receipt (Paloma, EPOS [8], [9]). **MISSING** (D-014).
2. **Product compliance fields:** IKPU (MXIK) and package code (UZ), NTIN (KZ), GS1 GTIN, VAT category, excise flag; tasnif lookup or validation; handling of the 11 Dec 2026 deactivation of generic IKPU codes [11]. **MISSING** (`tables.dart:72-91`).
3. **Marking workflow:** DataMatrix scan per unit at sale and at return; online permissive check with block reasons (already sold, expired, unknown); storing codes on sale and return lines; aggregated codes (КИТУ/SSCC) on goods receipts; marked-goods write-off act [15], [16], [18], [19]. **MISSING**.
4. **Receipt operation types:** sale, return, **advance (prepayment)**, **credit (instalment)**, **settlement of an advance or credit** ([2]; KG from 1 Jul 2027 [46]). **MISSING**.
5. **Tax regime per legal entity:** VAT 12% / 6% simplified / turnover tax 4% (UZ), 16% (KZ); several legal entities per organisation [20]–[22], [57]. **MISSING**.
6. **Non-returnable goods flag per category** and **country default return period** (UZ 10, KG 14, KZ 14) [36], [54], [61]. **PARTIAL** (`return_days` only).
7. **E-invoicing** (UZ e-faktura through Didox / Faktura.uz APIs; KG ЭСФ 2.0) for wholesale out and supplier invoices in [26]–[28], [41]. **MISSING**.
8. **Data-residency choice per tenant** (KZ must stay local; UZ adequacy list) and personal-data consent and deletion tools [33]–[35], [62]. **PARTIAL** (single `europe-west3` project, D-026).

### C2. Catalogue and pricing
9. **Variants matrix** (size × colour, with a barcode, price and stock per variant) for apparel and shoes [67], [70], [77]. **MISSING** (no variant table).
10. **Serial / IMEI per unit:** captured at receipt, mandatory scan at sale, warranty lookup, return of the same unit; Uzum requires an IMEI per phone unit [S] (buxgalter.uz marketplace article via search). **PARTIAL** (only `WarrantyClaims.serialNumber`, `tables.dart:428`).
11. **Batches and expiry (FEFO)** with expiry alerts and blocking, which aligns with the UZ permissive mode; for pharmacy also series, prescription flag and non-returnable flag [16], [66]. **MISSING**.
12. **Weighted goods with scale barcodes.** GS1 prefixes **20–29** are restricted-circulation numbers; their structure is set by each national GS1 member organisation, and some (e.g. GS1 UK) use **02** for in-store variable measure [V] GS1 [83], [84]. The POS needs a **configurable template** (prefix, PLU length, weight or price field, decimals) and PLU upload to label scales. **PARTIAL**: decimal qty and a weight prompt exist (`pos_actions.dart:66-82`, `tables.dart:8`), but no embedded-weight barcode parser (`submitSearch`, `pos_actions.dart:93-119`). **Risk:** loyalty card numbers are generated as EAN-13 with **prefix "29"** (`lib/features/customers/customer_logic.dart:303-312`), which collides with scale barcodes if a store's scales use 29.
13. **Multiple price lists** (retail, wholesale, VIP, per branch or per legal entity, minimum price as in 1C [73]) and **scheduled price changes**. **PARTIAL** (`price` + `wholesalePrice`, `tables.dart:78-80`).
14. **Price revaluation document (переоценка)** that changes prices as of a date, keeps an audit trail and reprints labels. **PARTIAL**: prices change only through a goods receipt (`GoodsReceiptItems.oldPrice/newPrice`, `tables.dart:223-224`).
15. **Kits / bundles / sets** (MoySklad, 1C "наборы", Loyverse components [67], [73], [75]). **MISSING**.
16. **Services** (non-stock items), labour lines, and service catalogues. **PARTIAL** (`trackStock=false` possible, `tables.dart:82`; no service type).
17. **Label printing:** price tags, barcode and shelf labels, thermal label printers (Lightspeed Dymo, Square [77], [79]). **IMPLEMENTED** for price tags as PDF (`lib/features/products/price_labels.dart`); direct ZPL/TSPL **MISSING** [A].

### C3. Documents and inventory
18. **Supplier returns** (return to vendor, with ledger effect and marked-goods handling). **MISSING** (no table; `SupplierLedger.kind` has no return kind, `tables.dart:228`).
19. **Warehouses and branches; transfers; internal orders.** **MISSING**: there is no warehouse entity. `stock_movements.type` lists `transfer` (`tables.dart:93-94`, label in `inventory_logic.dart:29`), but stock is one `Products.stockQty` (`tables.dart:84`).
20. **Write-off acts with reasons** (damage, expiry, theft) and approval. **PARTIAL** (movement type `writeoff`, `tables.dart:93`).
21. **Consignment / commission goods** in and out (MoySklad, 1C 2.3 [66], [73]). **MISSING**.
22. **Customer orders / special orders → purchase orders** (Lightspeed [77]). **MISSING** (purchase orders and auto-order exist; customer-driven POs do not).
23. **Reservations, layaway and pre-orders with deposits**, which require advance receipts (fiscal type "аванс"). **PARTIAL** (parked receipts, `Sales.status = held`, `tables.dart:269`).
24. **Repair / work orders:** device intake, status, parts used, labour, deposit, pickup receipt. **PARTIAL** (`WarrantyClaims` with statuses received → returned_to_client, `tables.dart:419-433`).
25. **Inventory** (partial counts, mobile scanning, blind count). **IMPLEMENTED** in basic form (`InventoryCounts/Items`, `tables.dart:400-417`); mobile and blind modes [A] not checked.

### C4. Money and finance
26. **Customer instalment schedules:** plan, down payment, separately shown markup, reminders, overdue handling, UZ 2027 caps (≤ 250 BCU, ≤ 12 months, charges ≤ half per year), credit-bureau export for ≥ 3 BCU [39]. **PARTIAL** (debt + limit + `dueDate`, `tables.dart:120-121`, `142`).
27. **Finance accounts** (cash desks, bank, card acquiring, wallets) with transfers between them; expense categories; P&L by store (BILLZ, MoySklad [43], [66]). **PARTIAL** (`CashMovements.expenseCategory`, `tables.dart:265`).
28. **Multi-currency:** USD-pegged prices shown in UZS, CBU rates (MoySklad CBU app [68]), multi-currency cash drawer. **MISSING** (D-004: one currency, fixed after the first sale).
29. **Cash collection (encashment)** with a bank-deposit confirmation trail. **IMPLEMENTED** (`CashMovements.kind = collection`, `tables.dart:259`); bank reconciliation **MISSING** [A].
30. **Payment integrations:** UzQR (mandatory 1 Jul 2026), Payme, Click, Uzum, Humo/Uzcard terminals, split payments across several cards (F-Kassa [68]), payment links. **MISSING** (manual "card / transfer + reference", D-014).
31. **Payroll:** salary + commission + bonuses + advances and fines, paid out from the cash desk (Poster payroll [69]). **PARTIAL** (`Users.commissionPercent`, `salesPlan`, `tables.dart:41-44`, motivation tab; no payroll documents).

### C5. Channels, integrations, platform
32. **Telegram notifications and owner bot** (Z-report, daily sales, low stock, debts due, conflicts) and Telegram receipts to customers (BILLZ [43]). **MISSING** (no match for "telegram" in `lib/`).
33. **Marketplace and online-store sync** (Uzum Market stock and orders; Telegram shop) [68]. **MISSING**.
34. **Data import** from Excel/CSV, MoySklad and 1C (catalogue, stock balances, customers with debts, suppliers with balances); BILLZ sells migration as a service [43]. **PARTIAL** (CSV product import, `lib/features/products/import_export.dart`).
35. **Public API and webhooks** (BILLZ OpenAPI, MoySklad, Lightspeed [43], [66], [76]). **MISSING**.
36. **Custom roles and permission matrix** (Lightspeed, Shopify POS Pro, MoySklad Проф [64], [76], [81]). **MISSING** (fixed roles owner / admin / manager / cashier / storekeeper, `tables.dart:31-35`, `lib/core/permissions.dart`).
37. **Tariff, limit and module licensing engine** (locations, registers, users, customers, SKUs; add-on modules) [43], [64]. **MISSING** (roadmap item 4).
38. **Hardware:** ESC/POS printers, cash drawer, scales (serial protocols), customer display, label printers, bank terminals, 2D scanners for DataMatrix. **MISSING** for direct drivers (roadmap item 2; PDF printing only).
39. **Owner mobile app / remote dashboard** (Poster Boss, BILLZ mobile [63], [69]). **MISSING** as a separate product (the Flutter app runs on Android).
40. **Cross-location returns and exchanges** (Square Premium, Shopify POS Pro [79], [81]). **PARTIAL** (sync allows returns on other registers; conflicts are noted in PROJECT_STATUS limitations).

---

## Verified facts vs. assumptions (summary list)

**Verified (primary or vendor source):** PKM-943 / UP-5813 basis; receipt field groups; IKPU generic-code deactivation on 11 Dec 2026 (PKM-833); Asl Belgisi group list and dates on gov.uz; expiry blocking from 1 Mar 2026; xTrace changes; UZ VAT 12%; threshold of 12,000 BCU from 1 Jun 2026 (PD-100); 6% regime; turnover tax 4%; 2026 QR penalties; e-invoice risk scoring; UzQR from 1 Jul 2026 and 0.65% fee; 2026 personal-data amendment and the 49-country list; UZ Consumer Law Arts. 10, 13, 14, 15, 18; KG ККМ obligation, ЭСФ exemptions, ЭТТН, Res. 639 postponements, Res. 737 ФПО rollout, EAEU traceability, water marking, VAT 12%, Art. 24 returns; KZ VAT 16% and threshold; all vendor pricing tables quoted from vendor pages (BILLZ, MoySklad, Poster, Loyverse, Lightspeed, Square, Shopify).

**Secondary (likely, check before building):** FM form (SAM/USB) and the 1 BCU fee; 2019 offline limit of 24 h; marking code mandatory on the receipt; scan-before-return rule; Art. 227-1 fine size; mandatory e-faktura since 2020 under PKM-522 and the exact data format; instalment regime details for 2027; KG sales-tax rates from 2025; KG VAT threshold of 30 m som; KZ KKM details (Art. 110/111, protocol 2.0.3, 72 h, 16 requisites); KZ localization (Art. 12); 1C feature list from the ITS table of contents.

**Assumptions (mine):** DataMatrix AI structure; no offline fallback for marked goods; DreamPOS needs a fiscal adapter rather than its own certification; receipt sequence for instalment sales; Frankfurt hosting acceptable for UZ; pricing-model conclusions; ✔ marks with [A] in the matrix.

---

## Sources

1. buxgalter.uz, «Внедрение онлайн-ККМ и виртуальных касс…» (2019) — https://buxgalter.uz/publish/doc/text154112_vnedrenie_onlayn-kkm_i_virtualnyh_kass_chto_nujno_znat_buhgalteru
2. buxgalter.uz, «Что должен содержать чек онлайн-ККТ…» — https://buxgalter.uz/ru/publish/doc/text189002_kakuyu_informaciyu_doljen_soderjat_chek_onlayn-kkm_i_virtualnoy_kassy11
3. gov.uz/soliq, «Выбор модели онлайн-ККТ за предпринимателем» — https://gov.uz/ru/soliq/news/view/19560 ; https://gov.uz/ru/soliq/news/view/22122
4. buxgalter.uz, «Что делать, если ваша онлайн-ККТ не соответствует…» — https://buxgalter.uz/publish/doc/text208964_chto_delat_esli_vasha_onlayn-kkt_ne_sootvetstvuet_ustanovlennym_trebovaniyam
5. buxgalter.uz, fiscal module articles — https://buxgalter.uz/ru/publish/doc/text163753_nujno_li_platit_za_zamenu_sgorevshego_fiskalnogo_modulya_1 ; https://www.norma.uz/nashi_obzori/kak_zaregistrirovat_fiskalnyy_modul_i_primenyat_onlayn-kkm
6. Rahmat virtual register manual — https://rhmt.uz/upload/Руководство_пользователя_Rahmat_Виртуальная_касса.pdf
7. buxgalter.uz, receipt line, IKPU and QR articles — https://buxgalter.uz/publish/doc/text172294_kak_pravilno_v_cheke_onlayn-kkm_sdelat_zapis_o_prodannyh_tovarah1 ; https://buxgalter.uz/publish/doc/text197657_kak_ubeditsya_chto_cheki_vashih_onlayn-kkm_ili_virtualnyh_kass_sootvetstvuyut_trebovaniyam_zakonodatelstva ; https://buxgalter.uz/publish/doc/text188544_pochemu_chek_mojet_ne_soderjat_nalogovoy_informacii
8. Paloma POS 2, Fiscalization in Uzbekistan — https://dashboard.palomapos.com/docs/en/pos-v2/fiscalization-uz
9. EPOS API — https://epos.uz/en/products/api
10. Poster marketplace, Multikassa — https://joinposter.com/en/applications/multikassa
11. gov.uz/soliq news 246045 (generic IKPU deactivation) — https://gov.uz/ru/soliq/news/view/246045
12. gov.uz/soliq, digital marking page — https://gov.uz/ru/soliq/activity_page/raqamli-markirovka
13. spot.uz, electric goods marking (23.10.2025) — https://www.spot.uz/ru/2025/10/23/electric-marking/
14. spot.uz, water marking for retail (27.03.2025) — https://www.spot.uz/ru/2025/03/27/sbg/
15. spot.uz, CRPT Turon (08.07.2026) — https://www.spot.uz/ru/2026/07/08/crpt-turon/
16. kun.uz, expired-product blocking (14.10.2025) — https://kun.uz/en/news/2025/10/14/uzbekistan-introduces-automatic-system-to-stop-sales-of-expired-products
17. buxgalter.uz, register settings and marking fines — https://buxgalter.uz/publish/doc/text189729_vlekut_li_nastroyki_kassy_narushenie_pravil_cifrovoy_markirovki
18. buxgalter.uz, returning marked goods through the online-KKT — https://buxgalter.uz/publish/doc/text172121_kak_oformit_vozvrat_tovara_s_cifrovoy_markirovkoy_cherez_onlayn-kkt
19. buxgalter.uz, marking changes from 1 Dec 2025 — https://buxgalter.uz/publish/doc/text211165_chto_menyaetsya_v_sisteme_cifrovoy_markirovki_s_1_dekabrya_2025_goda
20. PwC Tax Summaries, Uzbekistan Other taxes — https://taxsummaries.pwc.com/republic-of-uzbekistan/corporate/other-taxes
21. Rödl & Partner, Uzbekistan SME tax reforms 2026 — https://www.roedl.com/en/insights/uzbekistan-sme-tax-reforms-2026/
22. PwC Tax Summaries, Uzbekistan Taxes on corporate income — https://taxsummaries.pwc.com/republic-of-uzbekistan/corporate/taxes-on-corporate-income
23. kun.uz, VAT threshold raised fivefold (27.05.2026) — https://kun.uz/en/news/2026/05/27/uzbekistan-raises-vat-threshold-for-small-businesses-fivefold-and-eases-tax-burden-356944
24. EY, Uzbekistan tax updates 2026 — https://www.ey.com/en_uz/technical/tax-alerts/2026/01/uzbekistan-tax-updates-2026
25. EDICOM, e-invoicing in Uzbekistan — https://edicomgroup.com/electronic-invoicing/uzbekistan ; e-invoice.app — https://www.e-invoice.app/country/UZ
26. VATupdate, Uzbekistan e-invoicing booklet / summary — https://www.vatupdate.com/?p=355197 ; https://www.vatupdate.com/2025/07/16/timely-completion-of-electronic-invoices-required-for-goods-and-services-with-compliance-and-penalties-2
27. gov.uz/soliq, Electronic invoices (operator list) — https://gov.uz/ru/soliq/pages/elektron-hisobvaraq-fakturalar
28. buxgalter.uz, e-invoice operator comparison — https://buxgalter.uz/publish/doc/text157137_kakogo_operatora_esf_vybrat ; https://buxgalter.uz/ru/publish/doc/text171838_kak_opredelitsya_s_operatorom_esf_sravnitelnaya_tablica
29. kun.uz, UzQR Q&A (03.07.2026) — https://kun.uz/ru/news/2026/07/03/v-uzbekistane-zapushchen-uzqr-otvety-na-glavnyye-voprosy-ce5d99 ; https://www.kun.uz/ru/news/2026/07/03/tsb-s-poyavleniyem-uzqr-predprinimateli-ne-obyazany-ubirat-qr-kody-drugix-servisov-32c9cc
30. buxgalter.uz, who fiscalizes UzQR payments — https://buxgalter.uz/ru/publish/doc/text214567_kto_doljen_obespechivat_fiskalizaciyu_oplaty_po_edinomu_qr-kodu
31. kun.uz, QR payments limited by Tax Committee requirement (2022) — https://kun.uz/en/news/2022/11/01/peoples-ability-to-make-payments-via-qr-code-limited-due-to-new-requirement-of-stc
32. kun.uz, experts on data localization (22.07.2025) — https://kun.uz/en/news/2025/07/22/experts-urge-uzbekistan-to-revise-data-localization-rules-to-support-innovation
33. kun.uz, personal data law amended (28.03.2026) — https://kun.uz/en/news/2026/03/28/uzbekistan-amends-personal-data-law-to-facilitate-global-payment-systems
34. daryo.uz, personal data law amended (29.03.2026) — https://daryo.uz/en/2026/03/29/uzbekistan-amends-personal-data-law-for-domestic-storage-and-regulated-foreign-processing/
35. kun.uz, 49 countries approved (04.08.2026) — https://kun.uz/en/news/2026/08/04/uzbekistan-approves-49-countries-for-simplified-personal-data-transfers
36. lex.uz, Law No. 221-I «О защите прав потребителей» — https://lex.uz/ru/docs/14643
37. lex.uz, Rules of Retail Trade (PKM No. 75 of 13.02.2003) — https://lex.uz/ru/docs/243233
38. Kursiv, BNPL regulation (11.07.2025) — https://uz.kursiv.media/2025-07-11/bnpl-pod-kontrolem-zachem-uzbekistanu-regulirovat-rynok-rassrochki/amp/ ; KPMG Fintech UZ — https://assets.kpmg.com/content/dam/kpmg/uz/pdf/2024/Fintech%20UZ_Payments_POS%20Financing_BNPL-final.pdf
39. UzDaily, Central Bank explains new instalment rules (Aug 2026) — https://www.uzdaily.uz/en/uzbekistan-central-bank-explains-new-instalment-rules/
40. kun.uz, Central Bank tightens BNPL oversight (14.01.2026) — https://kun.uz/en/news/2026/01/14/central-bank-moves-to-tighten-oversight-of-bnpl-services
41. 24.kg, ГНС on ККМ, ЭТТН, ЭСФ (Oct 2025) — https://24.kg/ekonomika/348801_nalogovaya_slujbakr_razyyasnila_kto_doljen_primenyat_kkm_ettn_iesf/
42. kaktus.media, О!Касса — https://kaktus.media/doc/466723_registriryyte_kkm_onlayn_okassa_po_novym_standartam_dlia_biznesa.html
43. BILLZ — https://billz.io/ ; https://billz.io/prices ; https://docs.billz.io/
44. Tashkent Times, TBC buys a controlling stake in BILLZ — https://www.tashkenttimes.uz/business/15510-tbc-bank-group-buys-controlling-stake-in-billz ; DigitalBusiness.kz — https://digitalbusiness.kz/2025-10-06/vlozhili-200-tisyach-lichnih-sredstv-kak-startap-iz-uzbekistana-poluchil-12-mln-ot-krupnogo-banka/
45. 24.kg, ГНС simplifies deregistration of registers and POS terminals — https://24.kg/ekonomika/385826_gns_uprostit_snyatie_sucheta_kass_iPOS-terminalov/
46. economist.kg, ГНС cameras and ККМ postponements (29.09.2026) — https://economist.kg/biznes/2026/09/29/gns-kamery-biznesa-kkm.md
47. economist.kg, fiscal software for cafés, pharmacies and shops — https://economist.kg/en/cafes-pharmacies-and-shops-in-kyrgyzstan-fiscal-software/
48. 24.kg, traceability stock balances deadline (30.09.2026) — https://24.kg/article/391245
49. 24.kg, markets and malls to control sellers' taxes (29.09.2026) — https://24.kg/article/391058
50. Invest Compass (NIA KG), Taxation — https://invest.gov.kg/en/invest-compass/taxes/taxation
51. PwC Tax Summaries, Kyrgyzstan significant developments — https://taxsummaries.pwc.com/kyrgyzstan/corporate/significant-developments
52. economist.kg, taxes for business in Kyrgyzstan 2026 — https://economist.kg/biznes/2026/09/18/nalogi-biznes-kyrgyzstan-2026/
53. economist.kg, VAT threshold 8 → 30 m som (2021) — https://economist.kg/novosti/2021/10/07/registracionnyj-porog-po-nds-podnimut-s-8-mln-somov-do-30-mln-somov.md
54. economist.kg, consumer rights: returns (10.08.2026) — https://economist.kg/pravo-znat/2026/08/10/prava-potrebitelya-vozvrat-tovara/
55. ICNL, Kyrgyzstan's Digital Code and personal data — https://www.icnl.org/post/news/kyrgyzstans-digital-code-understanding-and-complying-with-personal-data-provisions
56. 24.kg, fines for processing personal data without registration — https://24.kg/english/332461_Kyrgyzstan_introduced_fines_for_work_with_personal_data_without_registration_/
57. uchet.kz, VAT 2026: rates, credit and exemptions — https://uchet.kz/news/nds-2026-stavki-zachet-i-lgoty-glavnoe/
58. finance.kz, new Tax Code of Kazakhstan 2026 — https://finance.kz/articles/novyi-nalogovyi-kodeks-kazahstana-2026 ; digitalbusiness.kz — https://digitalbusiness.kz/2026-01-02/nds-16-s-2026-goda-kto-platit-i-chto-budem-brat-v-zachet/amp/
59. UPPERSETUP, online cash registers in Kazakhstan 2026 — https://uppersetup.com/en/blog/online-cash-registers-in-kazakhstan-in-2026-who-must-use-a
60. Astana Hub, KKM liability in 2026 — https://astanahub.com/en/blog/administrativnaia-otvetstvennost-pri-rabote-s-kkm-v-2026-godu-chto-izmenilos-i-kakie-riski
61. adilet.zan.kz, KZ Law on Consumer Protection — https://adilet.zan.kz/rus/docs/Z100000274_ ; nur.kz — https://www.nur.kz/nurfin/personal/1943646-vozvrat-tovara-v-techenie-14-dney-vsegda-li-prav-pokupatel/
62. UPPERSETUP, personal data and localisation in Kazakhstan 2026 — https://uppersetup.com/en/blog/personal-data-and-localisation-in-kazakhstan-in-2026-law-no ; AmCham KZ brief — https://amcham.kz/wp-content/uploads/2026/05/2026-05-15_AmCham_DataLocalization_Issue-Brief_ENG_v5.pdf
63. App Store, BILLZ 2.0 Desktop / Mobile — https://apps.apple.com/us/app/id6443713618 ; https://apps.apple.com/us/app/id6444280664
64. MoySklad tariffs — https://www.moysklad.ru/subscription/
65. MoySklad, new tariffs from 1 July 2026 — https://www.moysklad.ru/subscription-2026/ ; https://www.moysklad.ru/news/novye-tarify-s-1-iyulya-2026/
66. MoySklad features — https://www.moysklad.ru/vozmozhnosti/ ; https://www.moysklad.ru/reshenija/uchet-tovarov/
67. MoySklad site map (llms.txt) — https://www.moysklad.ru/llms.txt
68. MoySklad integrations for Uzbekistan — https://www.moysklad.ru/integratsii/dlya-uzbekistana/
69. Poster pricing — https://joinposter.com/en/pricing
70. Poster retail — https://joinposter.com/en/business/shop
71. Poster, Kaspi POS integration — https://joinposter.com/en/applications/kaspi
72. 1C:Розница — https://v8.1c.ru/retail/
73. 1C ITS, Розница 3.0 / 2.3 documentation — https://its.1c.ru/db/retail30doc ; https://its.1c.ru/db/retaildoc
74. Infostart, 1C:Розница prices — https://infostart.ru/soft1c/1c-roznica/
75. Loyverse pricing — https://loyverse.com/pricing
76. Lightspeed Retail pricing — https://www.lightspeedhq.com/pos/retail/pricing/
77. Lightspeed Retail features — https://www.lightspeedhq.com/pos/retail/features/
78. Lightspeed X-Series help center, product updates — https://x-series-support.lightspeedhq.com/hc/en-us/articles/47317550050971-February-product-updates-roundup
79. Square for Retail pricing — https://squareup.com/us/en/point-of-sale/retail/pricing
80. Square, vendor management and purchase orders — https://squareup.com/gb/en/point-of-sale/retail/features/vendor-management ; https://squareup.com/help/ca/en/article/6240-purchase-order-management
81. Shopify POS pricing — https://www.shopify.com/pos/pricing
82. Shopify Community, serial numbers at checkout — https://community.shopify.com/t/in-pos-i-would-like-to-track-the-serial-number-of-certain-products-at-checkout/305374 ; Shopify App Store, Layaway — https://apps.shopify.com/layaway-1
83. GS1, Summary of GS1 MO prefixes 20–29 — https://www.gs1.org/docs/barcodes/SummaryOfGS1MOPrefixes20-29.pdf
84. GS1 UK, how to barcode variable measure items — https://gs1uk.org/support-training/help-to-use-and-implement-gs1-standards/barcode-variable-measure-items
