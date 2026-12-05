# Zakat Rulings Reference for the Sure Zakat Feature

Use this file as the rule source when implementing the zakat calculator in `ameensalahat/sure`. Version 2: adds verified Hanbali positions and corrects some Shafi'i rules.

How the feature is built (settings, gating, the review, the harvest calculator and the AI asset suggestion) is in the [Zakat guide](../llm-guides/zakat.md).

## Rules for the implementing agent

- **Do not invent rulings.** Every row marked `NEEDS_SCHOLAR` must not be auto-calculated. Show it to the user as "ruling not configured" and let them decide (include / exclude / custom amount).
- **Separate three buckets** for every account: `zakatable`, `exempt`, `purify` (haram/riba amounts that must be given away in full — never counted in zakat, never "purified" by paying 2.5%).
- **Ask the user** for facts the app cannot know: Islamic vs conventional, intent (trading vs long-term vs personal use), interest earned, who the asset belongs to, whether a debtor is able to pay.
- **Madhhab is a setting** (`shafii`, `hanbali`, `hanafi`, `maliki`). Every madhhab-dependent rule is in the "Madhhab-dependent rules" table. Do not mix rules from different madhhabs in one calculation.
- **Nisab basis is a setting** (`gold_85g`, `silver_595g`, or `lower_of_two`) — see the nisab rule below. Do not hard-code it.
- Rate: 2.5% per lunar year (354 days).
- Rulings on modern products (bank interest, bonds, insurance, credit cards, crypto, stocks, pensions) come from contemporary bodies and **apply the same in all four madhhabs**.

## Status legend

| Status | Meaning |
| --- | --- |
| `VERIFIED` | Backed by a cited resolution, hadith, classical text, or fatwa (see Sources) |
| `DISPUTED` | Credible authorities disagree; expose as a user/scholar setting |
| `NEEDS_SCHOLAR` | No verified source found; do not auto-calculate |

## Madhhab-dependent rules

| Rule | Shafi'i (`shafii`) | Hanbali (`hanbali`) | Hanafi (`hanafi`) | Maliki (`maliki`) | Evidence | Status |
| --- | --- | --- | --- | --- | --- | --- |
| Nisab drops during the year — **cash, gold, silver** | Hawl breaks; restarts when nisab is reached again | Hawl breaks; restarts when nisab is reached again | Hawl does not break; only start and end of year count (breaks only if wealth goes to zero) | Hawl breaks | al-Nawawi, al-Majmu' 5/506; al-Bahuti, Kashshaf al-Qina' 2/179; IslamOnline | VERIFIED |
| Nisab drops during the year — **trade goods** | Preferred view: does not break; only end of year counts | Breaks | Only start and end count | Does not break; only start and end count | IslamOnline (nisab during hawl) | VERIFIED |
| New money received mid-year (gift, inheritance, salary — not profit) | Own separate hawl from the day received | Own separate hawl from the day received | Joins the existing hawl | Own separate hawl | al-Jaziri, al-Fiqh 'ala al-Madhahib al-Arba'a | VERIFIED |
| Trade profit during the year | Joins the principal's hawl, even if principal is below nisab | Joins the principal's hawl **only if the principal reached nisab**; otherwise hawl starts when the total reaches nisab | Joins the existing hawl | Joins the principal's hawl, even if principal is below nisab | al-Jaziri; Ibn Baz fatwa 10841 | VERIFIED |
| Debts the user owes (deduction) | Not deducted | Deducted: pay the debt first, zakat on the remainder if ≥ nisab | Debts owed to people are deducted (all wealth except crops) | Deducted from cash unless other goods can cover the debt | Dar al-Ifta Egypt 15928 | VERIFIED |
| Debt owed **to** the user — debtor able to pay | Zakat due at the end of every year | Zakat due every year, but paid only when the debt is received, for all past years | Paid when received, for all past years | Depends on debt type (merchant's sale debt: every year; a loan: one year only, on receipt) | IslamOnline (zakat on debts); IIFA 1 (1/2) | VERIFIED |
| Debt owed **to** the user — debtor unable or unwilling to pay | Preferred view: paid when received, for past years | Two narrations from Ahmad: no zakat, or paid on receipt for past years | Paid when received, for past years | One year's zakat when received | IslamOnline (zakat on debts) | DISPUTED (Hanbali) |
| Permissible women's jewellery that is worn | No zakat (well-known view) | No zakat (well-known view of the school); a narration from Ahmad says zakat is due, and Ibn Baz prefers that it is due | Zakat due | No zakat | IslamQA 221758; Ibn Baz fatwa 5579 | VERIFIED per madhhab |
| Paying zakat early (before the hawl ends) | Allowed | Allowed | Allowed | Not allowed | IslamOnline (early payment) | VERIFIED |

## Account types (`accounts.accountable_type` + `subtype`)

| accountable_type | subtype | Condition / user input | Halal status | Zakat treatment | Bucket | Evidence | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| Depository | cash | — | Halal | Full balance | zakatable | IIFA 21 (9/3) | VERIFIED |
| Depository | checking | No interest | Halal | Full balance | zakatable | — | VERIFIED |
| Depository | checking | Earns interest | Interest = haram | Capital zakatable; interest to purify | zakatable + purify | IIFA 10 (10/2) | VERIFIED |
| Depository | savings | Conventional (interest) | Interest = haram | Capital zakatable; interest to purify | zakatable + purify | IIFA 10 (10/2) | VERIFIED |
| Depository | savings | Islamic (profit-sharing) | Halal in principle | Capital + profit | zakatable | IIFA 10 (10/2) endorses Islamic banking; the specific product depends on the bank's Sharia board | VERIFIED |
| Depository | cd | Conventional (fixed interest) | Haram (interest) | Capital zakatable every year even if locked; interest to purify | zakatable + purify | IIFA 10 (10/2) | VERIFIED |
| Depository | cd | Islamic term deposit | Halal in principle | Capital + profit | zakatable | IIFA 10 (10/2) | VERIFIED |
| Depository | money_market | Conventional | Haram (interest) | Capital zakatable; interest to purify | zakatable + purify | IIFA 10 (10/2); IIFA 62 (11/6) | VERIFIED |
| Depository | hsa | — | Depends on holdings | Unknown | — | None found | NEEDS_SCHOLAR |
| Investment | brokerage, cash_management, mutual_fund, angel, isa, tfsa, non-registered, pea, indian_stocks, indian_equity, indian_etf | Per holding (see Securities table) | Depends on holdings | See Securities table | per holding | IIFA 63 (1/7); IIFA 28 (3/4) | VERIFIED |
| Investment | pension, retirement, workplace_pension_uk, epf, super, smsf | Locked, not accessible | Depends on holdings | No zakat until received; then add to wealth as new money | exempt (until received) | IslamQA 252545 | VERIFIED |
| Investment | 401k, roth_401k, 403b, 457b, tsp, ira, roth_ira, sep_ira, simple_ira | Withdrawable with penalty | Depends on holdings | Unknown | — | None found | NEEDS_SCHOLAR |
| Investment | 529_plan, hsa, ugma, utma, lisa, fhsa, resp, rdsp, rrsp, rrif, lira, lif, lrif, prif, rlif, dpsp, prpp, sipp, assurance_vie, pillar_3a, riester, nps, apy | ugma/utma legally belong to the child | Depends on holdings | Unknown | — | None found | NEEDS_SCHOLAR |
| Investment | trust | — | Unknown | Unknown | — | None found | NEEDS_SCHOLAR |
| Investment | ppf, nsc, kvp, scss, pomis, fd, rd, ssy | Guaranteed interest | Haram (interest) | Capital zakatable; interest to purify | zakatable + purify | IIFA 10 (10/2) | VERIFIED |
| Investment | g_sec, sdl, corporate_bond, infrastructure_bond, tax_free_bond | Interest-bearing bonds | Haram | Capital zakatable; interest to purify | zakatable + purify | IIFA 62 (11/6) | VERIFIED |
| Investment | life_insurance | Conventional | Haram | Exclude from the calculation; flag it | — | IIFA 9 (9/2) | VERIFIED |
| Investment | gold, gold_etf, gold_mf | Spot + fully allocated real gold | Halal with conditions | Market value as gold | zakatable | AAOIFI Standard 57 | VERIFIED |
| Investment | sgb | Pays fixed interest on top of the gold price | Unknown | Unknown | — | None specific | NEEDS_SCHOLAR |
| Investment | other | — | Unknown | Unknown | — | — | NEEDS_SCHOLAR |
| Crypto | wallet, exchange | — | Disputed (IIFA deferred; Egypt Dar al-Ifta prohibits) | If owned: treat as money, 2.5% of full market value including gains | zakatable | IIFA 237 (8/24); Dar al-Ifta Egypt 4205; IslamQA 505892 | DISPUTED |
| Property | single_family_home, apartment, condominium, townhouse, multi_family_home, second_home | Lived in (personal use) | Halal | None | exempt | Bukhari 1464 | VERIFIED |
| Property | investment_property, commercial, plot, agri_land | Rented out | Halal if the use is halal | 2.5% of the rent only, not the property value. **Hawl start is disputed:** IIFA says one year after the rent is received; the Saudi Permanent Committee says from the contract date | zakatable (rent only) | IIFA 2 (2/2); IslamQA 132521 | DISPUTED (hawl start) |
| Property | any | Held for sale | Halal | Market value as trade goods | zakatable | IslamQA 130487 (consensus reported by Ibn al-Mundhir) | VERIFIED |
| Property | agri_land | Produces crops | — | Crop zakat on each harvest, not on the land (see Crops below) | — | See Crops | See Crops |
| Vehicle | — | Personal use | Halal | None | exempt | Bukhari 1464 | VERIFIED |
| Vehicle | — | Held for sale | Halal | Market value | zakatable | IslamQA 130487 | VERIFIED |
| OtherAsset | — | Permissible women's jewellery that is worn | Halal | Per madhhab (see Madhhab-dependent rules) | madhhab-dependent | IslamQA 221758; Ibn Baz 5579 | VERIFIED per madhhab |
| OtherAsset | — | Jewellery stored as savings, or prohibited/disliked jewellery | — | Zakat due | zakatable | IslamQA 546902 (al-Nawawi, al-Majmu') | VERIFIED |
| OtherAsset | — | Business inventory | Halal | Market value | zakatable | IslamQA 130487 | VERIFIED |
| OtherAsset | — | Money owed to the user | Halal | Per madhhab and debtor's ability to pay (see Madhhab-dependent rules) | madhhab-dependent | IIFA 1 (1/2); IslamOnline | VERIFIED / DISPUTED |
| OtherAsset | — | Anything else | Unknown | Unknown | — | — | NEEDS_SCHOLAR |
| CreditCard | credit_card | Contract has an interest condition | Not permissible (even if paid within the grace period) | Debt: see Madhhab-dependent rules | — | IIFA 108 (2/12) | VERIFIED |
| CreditCard | credit_card | No interest condition (Islamic card) | Permissible | Debt: see Madhhab-dependent rules | — | IIFA 108 (2/12) | VERIFIED |
| Loan | mortgage, home_equity | Conventional (interest) | Haram | Debt: see Madhhab-dependent rules | — | IIFA 50 (1/6) | VERIFIED |
| Loan | student, auto, business, line_of_credit, other | Conventional (interest) | Haram | Debt: see Madhhab-dependent rules | — | IIFA 10 (10/2) | VERIFIED |
| Loan | any | Islamic financing (murabaha, istisna') or interest-free loan | Halal | Debt: see Madhhab-dependent rules | — | IIFA 50 (1/6) | VERIFIED |
| OtherLiability | — | Interest-free | Halal | Debt: see Madhhab-dependent rules | — | — | VERIFIED |
| OtherLiability | — | With interest | Haram | Debt: see Madhhab-dependent rules | — | IIFA 10 (10/2) | VERIFIED |

## Securities (`securities.asset_sub_class`, holdings inside Investment/Crypto accounts)

| asset_sub_class | Halal status | Zakat treatment | Evidence | Status |
| --- | --- | --- | --- | --- |
| stock | Halal if it passes screening (business halal; interest debt ≤30%, interest deposits ≤30%, impermissible income ≤5% — purify that portion). IIFA 63 is stricter: mixed companies are prohibited | Held for trading: 2.5% of market value. Held long-term: 2.5% of dividends if the company's zakat data is unavailable. Skip if the company already pays zakat | IIFA 63 (1/7); AAOIFI screening; IIFA 28 (3/4) | DISPUTED (screening strictness) |
| etf | Depends on holdings | Same as stock | IIFA 63; IIFA 28 | DISPUTED |
| mutual_fund | Depends on holdings | Same as stock | IIFA 63; IIFA 28 | DISPUTED |
| private_equity | Halal if the business is halal | Same as stock | IIFA 63 | VERIFIED |
| bond | Haram (conventional) | Capital zakatable; interest to purify | IIFA 62 (11/6) | VERIFIED |
| loan | Haram (interest instruments) | Capital zakatable; interest to purify | IIFA 10 (10/2) | VERIFIED |
| cash | Halal (unless interest-bearing) | Full value | IIFA 21 (9/3) | VERIFIED |
| cryptocurrency | Disputed | Full market value if owned | IIFA 237; Dar al-Ifta Egypt 4205; IslamQA 505892 | DISPUTED |
| precious_metal | Halal with spot + allocation conditions | Market value as gold/silver | AAOIFI Standard 57 | VERIFIED |
| commodity | Spot: halal. Futures/options: not permissible | If held for sale: market value | IIFA 63 (1/7) | VERIFIED |
| real_estate (REITs) | Unknown | Unknown | None specific | NEEDS_SCHOLAR |
| collectible | Halal | Only if held for sale | Bukhari 1464; IslamQA 130487 | VERIFIED |

## Crops (zakat on a harvest)

Worked out per harvest by the harvest calculator (`Zakat::Harvest`), outside the yearly calculation. Only the Hanafi rows are implemented.

| Rule | Hanafi | Evidence | Status |
| --- | --- | --- | --- |
| Rate | A tenth where the land is watered by rain, rivers or springs; half a tenth where watering cost the owner (wells, pumps, bought water) | Bukhari 1483; Dar al-Ifta Egypt 15610 | VERIFIED |
| Mixed watering | The way used for most of the season decides | Dar al-Ifta Egypt 15610 | VERIFIED |
| Nisab and hawl | Abu Hanifa: none; due on any amount at harvest. Abu Yusuf and Muhammad: five awsuq, storable crops only | Dar al-Ifta Egypt 15610 | VERIFIED (school position per Abu Hanifa) |
| Kharaj land | No tenth on land that pays kharaj | Dar al-Ifta Egypt 15610 | VERIFIED |
| Growing costs deducted first | Disputed; the calculator uses the harvest the user enters | Dar al-Ifta Egypt 13476 (deducts costs) | DISPUTED |
| Five awsuq in kilograms | About 653 kg is a common estimate; figures differ | — | NEEDS_SCHOLAR (shown as a note only) |

## Hawl and nisab rules (all madhhabs)

| Rule | Detail | Evidence | Status |
| --- | --- | --- | --- |
| Hawl | One lunar year (354 days) | Ibn Umar (mawquf, sahih), Sahih al-Tirmidhi 632; the marfu' version is weak | VERIFIED |
| Nisab basis | Options: gold 85 g, silver 595 g, or the lower of the two. Ibn Baz: the lower of the two nisabs. Saudi Permanent Committee, Council of Senior Scholars, Muslim World League Fiqh Council: silver, as more beneficial to the poor. Hanbali text al-Rawd al-Murbi': value trade goods by whichever metal is more beneficial to the poor | Ibn Baz 5774; IslamQA 370380; IslamQA 505892 | DISPUTED |
| Haram money | Not owned, so no zakat; must be given away in full | Requires complete ownership | VERIFIED (principle) |
| Deduct only the next 12 months of loan installments | No verified source | — | NEEDS_SCHOLAR |

## Sources

- Bukhari 1483 (a tenth for land watered by the sky and springs, half a tenth for land watered by irrigation): https://sunnah.com/bukhari:1483
- Dar al-Ifta Egypt 15610 Crops in the Hanafi school: https://www.dar-alifta.org/ar/fatwa/details/15610
- Dar al-Ifta Egypt 13476 Crops and paying them: https://www.dar-alifta.org/ar/fatwa/details/13476

- IIFA 10 (10/2) Bank interest: https://iifa-aifi.org/en/32234.html
- IIFA 21 (9/3) Paper money takes the rulings of gold and silver, zakat included: https://iifa-aifi.org/en/32270.html
- IIFA 28 (3/4) Zakat on shares: https://iifa-aifi.org/en/32294.html
- IIFA 108 (2/12) Credit cards: https://iifa-aifi.org/en/32584.html
- IIFA 237 (8/24) Electronic currencies: https://iifa-aifi.org/en/5980.html
- IIFA 63 (1/7) Financial markets: https://iifa-aifi.org/en/32438.html
- IIFA 1 (1/2) Zakat on debts: https://iifa-aifi.org/en/32192.html
- IIFA 2 (2/2) Real estate and rent: https://iifa-aifi.org/en/32196.html
- IIFA 9 (9/2) Insurance: https://iifa-aifi.org/en/32229.html
- IIFA 50 (1/6) Housing finance: https://iifa-aifi.org/en/32395.html
- IIFA 62 (11/6) Bonds: https://dorar.net/en/feqhia/548 and https://islamqa.info/en/answers/98152
- AAOIFI Standard 57 Gold: https://www.gold.org/gold-standards/shariah-gold
- AAOIFI stock screening: https://fiqhcouncil.org/halal-stock-investing-shariah-standards-explained/
- Dar al-Ifta Egypt 15928 Debts by madhhab: https://www.dar-alifta.org/ar/fatwa/details/15928
- Dar al-Ifta Egypt 14139 Bitcoin: https://www.dar-alifta.org/ar/fatwa/details/14139
- al-Jaziri, al-Fiqh 'ala al-Madhahib al-Arba'a (new money and profit by madhhab): https://shamela.ws/book/9849/552
- IslamOnline, nisab dropping during the hawl by madhhab: https://fiqh.islamonline.net/%D8%A7%D9%84%D9%86%D8%B5%D8%A7%D8%A8-%D8%A3%D8%AB%D9%86%D8%A7%D8%A1-%D8%A7%D9%84%D8%AD%D9%88%D9%84/
- IslamOnline, zakat on debts owed to you by madhhab: https://fiqh.islamonline.net/%D8%A7%D9%84%D8%B2%D9%83%D8%A7%D8%A9-%D9%81%D9%8A-%D8%A7%D9%84%D8%AF%D9%8A%D9%86/
- IslamQA 99381 (al-Nawawi al-Majmu' 5/506; al-Bahuti Kashshaf al-Qina' 2/179): https://islamqa.info/ar/answers/99381
- IslamQA 252545 Pensions: https://islamqa.info/ar/answers/252545
- IslamQA 221758 Jewellery: https://islamqa.info/ar/answers/221758
- Ibn Baz 5579 Jewellery (Hanbali well-known view): https://binbaz.org.sa/fatwas/5579
- IslamQA 546902 al-Nawawi on jewellery: https://islamqa.info/ar/answers/546902
- IslamQA 130487 Trade goods: https://islamqa.info/ar/answers/130487
- IslamQA 505892 Crypto zakat: https://islamqa.info/ar/answers/505892
- IslamQA 370380 Nisab of paper money: https://islamqa.info/ar/answers/370380
- Ibn Baz 5774 Nisab of paper money: https://binbaz.org.sa/fatwas/5774
- IslamQA 132521 Rent hawl start: https://islamqa.info/ar/answers/132521
- Sahih al-Bukhari 1464: https://sunnah.com/bukhari:1464
- Hawl hadith grading: https://surahquran.com/Hadith-81712.html
- Ibn Baz 10841 Profit follows capital: https://binbaz.org.sa/fatwas/10841
- Early payment: https://fiqh.islamonline.net/%D9%87%D9%84-%D9%8A%D8%AC%D9%88%D8%B2-%D8%A5%D8%AE%D8%B1%D8%A7%D8%AC-%D8%A7%D9%84%D8%B2%D9%83%D8%A7%D8%A9-%D9%82%D8%A8%D9%84-%D9%88%D9%82%D8%AA-%D9%88%D8%AC%D9%88%D8%A8%D9%87%D8%A7/
