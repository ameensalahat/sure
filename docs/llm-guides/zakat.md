# Zakat

Zakat is a preview feature that works out a user's zakat from their Sure accounts. It follows
the rulings in [zakat-rulings.md](../zakat/zakat-rulings.md), which is the source for every
rule. This guide covers how the feature is built and how its parts fit together. For a ruling
itself, go to that file; never put a ruling in code that the file does not hold. The
submission documents (architecture, presentation and references, as PDFs) are in [docs/aidocs](../aidocs/README.md).

## Who sees it

Two conditions must both hold before any zakat page or link appears:

1. **Preview features are on** (`require_preview_features!`, see
   [preview-feature gating](gating-a-preview-feature.md)).
2. **The user's religion is Islam.** The user picks it on *Settings → Preferences*, in a
   Religion section that is shown only while preview features are on. The options are
   "Prefer not to say", Islam and Other.

How the gate is built:

- `User::RELIGIONS = %w[islam other]`. `User#religion` reads `preferences["religion"]` and
  returns nil for any other value; `User#religion_islam?` is the check.
- `Settings::PreferencesController#update` permits `:religion`. A blank value deletes the key,
  and an unknown value is ignored.
- `ZakatGateable` (`app/controllers/concerns/zakat_gateable.rb`) adds both before actions. Every
  zakat controller includes it instead of calling `require_preview_features!` itself. A user who
  fails the religion check is sent to the Preferences page with the alert
  `zakat.religion_required`, and a non-HTML request gets 403.
- `ZakatHelper#zakat_nav_item` returns nil unless `Current.user&.religion_islam?`. The tab shows
  even while zakat is off, so the page can ask the user to turn it on.
- The zakat hint in the Other Asset form (`app/views/other_assets/_form.html.erb`) has the same
  check.

A new zakat controller must `include ZakatGateable`. Most controllers also redirect to the
settings page until zakat is enabled (`require_zakat_enabled!` or a check in the action).

## Code map

| Area | Files |
| --- | --- |
| Settings | `Zakat::Settings` (under `users.preferences["zakat"]`), `Zakat::SettingsController`, `zakat/settings/edit` |
| Due dates | `Zakat::DueDates`, `Zakat::FirstZakatDate` |
| Calculation | `Zakat::Calculator`, `Zakat::Result`, `Zakat::Line`, `Zakat::Valuation`, `Zakat::ValueDates`, `Zakat::Nisab` |
| Rules | `Zakat::Madhhab` (registry), `Zakat::Madhhab::Base`, `Zakat::Madhhab::Hanafi` with `hanafi/account_rules.rb` and `hanafi/hawl.rb`, `Zakat::Madhhab::HarvestRule` |
| Review questions | `Zakat::Questions`, `Zakat::Question`, `Zakat::AnswersController` |
| Asset type suggestion (AI) | `Zakat::AssetTypeSuggester`, `Zakat::AssetSuggestionsController`, `zakat_asset_suggestion_controller.js`, `config/zakat/other_asset_*.json` |
| Ownership | `Zakat::Ownership`, `Zakat::OwnershipQuestions`, `Zakat::OwnershipsController` |
| Interest | `Zakat::InterestDetector`, `Zakat::IslamicInstitutions` (`config/zakat/islamic_institutions.yml`), `Zakat::Purifications` |
| Payments | `Zakat::Payments`, `Zakat::PaymentsController` |
| Past years | `Zakat::PastYears`, `Zakat::PastYearsController` |
| Harvest calculator | `Zakat::Harvest`, `Zakat::HarvestsController` |
| Explanations | `Zakat::Explanation`, `Zakat::CalculationSteps`, `Zakat::Sources` (`config/zakat/sources.yml`), `Zakat::Flow` (Sankey data) |
| Views | `app/views/zakat/` (`show`, `review`, partials, one folder per controller) |
| Helpers | `ZakatHelper` (`zakat_nav_item`, `zakat_money`, `zakat_value`, `zakat_kg`) |
| Locales | `config/locales/views/zakat/en.yml`; religion strings in `config/locales/views/settings/preferences/en.yml` |

Routes (`config/routes.rb`):

```ruby
resource :zakat, only: :show, controller: "zakat"
namespace :zakat do
  resource :settings, only: %i[edit update]
  resources :payments, only: :create
  resources :purifications, only: :create
  resource :answers, only: :update
  match "asset_suggestions/:account_id", to: "asset_suggestions#create", via: %i[post patch], as: :asset_suggestion
  resources :ownerships, only: :update
  resource :past_years, only: :show
  resource :harvest, only: :show
end
```

## Configuration

`config/zakat.yml` (read through `Zakat::Config`):

| Key | Value | Meaning |
| --- | --- | --- |
| `rate` | 0.025 | 2.5% of net zakatable wealth |
| `lunar_year_days` | 354 | Length of a hawl and the gap between due dates |
| `troy_ounce_grams` | 31.1035 | XAU/XAG rates are quoted per troy ounce |
| `nisab_grams` | gold 85, silver 595 | Nisab weights |
| `stale_value_days` | 90 | A value older than this before the zakat date is flagged. It still counts. |

The other files in `config/zakat/`:

- `sources.yml`: every source a rule cites. `test/models/zakat/sources_test.rb` fails when a rule
  cites a source with no entry.
- `islamic_institutions.yml`: fully Islamic banks.
- `other_asset_catalog.json` and `other_asset_destinations.json`: the catalog used by the asset
  type suggestion.

## Settings

`Zakat::Settings` keeps everything under `users.preferences["zakat"]`. Nothing is written until
`#update!` or `#answer!`, and both raise `ArgumentError` on an invalid value without writing.

| Setting | Values |
| --- | --- |
| `enabled` | Zakat is off until the user turns it on |
| `madhhab` | `Zakat::Madhhab.available`; only `hanafi` today |
| `nisab_basis` | `gold_85g`, `silver_595g`, `lower_of_two` |
| `zakat_date` | The user's first (or any past) zakat date |
| `accounts` | `{ account_id => { "metal" => "gold" or "silver" } }`, only for accounts the user owns |
| `answers` | `{ question_key => { "account_id[:security_id]" => value } }`, kept per user because intention belongs to each owner |

### Zakat date and its suggestion

The zakat date anchors the hawl. `Zakat::DueDates` repeats it every 354 days: `current` is the
latest due date on or before today, or the first one while it is still ahead.

When the user has no zakat date yet, `Zakat::FirstZakatDate#suggestion` walks the daily balances
from the earliest one. It finds the first Hanafi hawl that completes: net wealth at or above
nisab on the first and last day, and zakatable wealth never reaching zero in between. A hawl
that is still running gives its future end date with `complete: false`.

On the settings form, the date field is **prefilled** with that suggestion
(`@settings.zakat_date || @suggestion&.zakat_date`). A hint below the field says where the date
came from. The suggestion is not saved until the user submits the form, so the user can accept
it or change it to the day they actually pay. Once a date is saved, no suggestion is computed.

## The zakat page

`ZakatController#show` builds `Zakat::Calculator#result`.

1. **Review first.** When `Zakat::Questions#review` has questions, the page renders `review`
   until the user submits it. Submitting sets `session[:zakat_reviewed]`. The questions are the
   facts the rules depend on: `other_asset_kind`, its free-text description `other_asset_other`,
   `hold_to_sell`, `repayment_expected` and `share_intent`. The madhhab decides which of them
   matter (`relevant_question_keys`). `Zakat::Questions#save!` writes every answer in one go, and
   for `other_asset_kind` it also sets the account's subtype.
2. **Shares.** With the status `needs_ownership`, the owner confirms how a shared account is
   split (`Zakat::OwnershipsController`). With `waiting_for_owner`, another owner has to do it
   first. In both cases the lines show without totals.
3. **Result.** The total, the nisab check, the zakat due and what remains after payments recorded
   in the "Zakat" category. While the zakat date is still ahead the figures are an estimate using
   today's values. Once it has passed, `upcoming` estimates the next due date.
4. **Calculation.** One row per account or holding, with its treatment (`zakatable`, `exempt`,
   `deductible`, `needs_answer`, `purify`), the user's share and a stale-value flag. Each row
   explains itself (`Zakat::Explanation`), and "Why this amount?" lists the steps with their
   sources (`Zakat::CalculationSteps`, `_sources.html.erb`).
5. **Interest.** `Zakat::InterestDetector` finds interest the user received and has not given
   away. It is taken out of the zakat base. A form records giving it away as an "Interest
   purification" transaction, which is not zakat.
6. **Hawl and payment.** The hawl detail and a payment dialog that records a transaction in the
   "Zakat" category. Both categories are created the first time they are used.

Result statuses: `due`, `not_due`, `disabled` (redirects to settings), `missing_settings`,
`missing_prices` (no XAU/XAG rate), `needs_ownership`, `waiting_for_owner`.

### Past years

`/zakat/past_years?years=N` works out the last N completed years for zakat that was not paid.
Each year is calculated on its own zakat date with that date's values. Unpaid zakat from one year
is not deducted from the next, by the product owner's decision.

## "Suggest type" for an Other Asset (Gemini)

In the review, an Other Asset whose kind is "Other / not sure" shows a description box and a
**Suggest type** button. The button posts to `zakat_asset_suggestion_path(account)`, which
accepts PATCH because the review form submits with `_method=patch`. The suggestion renders in
that question's Turbo frame. Nothing is saved: **Use** fills the kind select and submits the
review form, so the answer is saved through the normal answers flow.

What the AI receives and what comes back:

- **Only the account name and the description the user typed** are sent. No balance, no other
  account and no user data. The route `classify_asset` in `Ai::Routes::MATRIX` declares exactly
  `asset_name` and `asset_description`.
- The reply must match a strict JSON schema (`decision`, `target_id`, `evidence`). The decision
  must be one of `route`, `subtype`, `case`, `clarify` or `no_match`, and the target must belong
  to that decision's list in the catalog. The evidence must be quoted from the user's own text.
  Anything else raises `InvalidOutput`, and the user sees a generic failure message.
- Clear resale wording and clear debt direction ("I lent", "I owe him") override the model.
- Catalog ids map to Sure's `OtherAsset::SUBTYPES` through `KIND_FOR`. For example,
  `incoming_cheque` maps to `cheque` and `trade_inventory` to `trade_goods`.

How it is configured:

| Variable | Default | Notes |
| --- | --- | --- |
| `GEMINI_API_KEY` | none | Turns the route on. Server-side only: put it in `.env.local` (never committed) or the server environment, never in code or the frontend. |
| `GEMINI_MODEL` | `gemini-3.5-flash-lite` | Must support structured output |
| `GEMINI_REQUEST_TIMEOUT` | 30 | Seconds |

`Ai::LegacyEnvConfig#gemini` builds an OpenAI-compatible endpoint at
`https://generativelanguage.googleapis.com/v1beta/openai`. Gemini serves only `classify_asset`.
The controller uses `requires_ai :classify_asset`, so the button is hidden and the request is
refused when there is no key or the user has not consented to AI (`users.ai_enabled`). The
transport call is `Ai::Transport::Base#generate_json`. See the [AI pipeline guide](ai-pipeline.md)
for routes and usage rows, and regenerate its route table after changing the route.

## Harvest calculator

*Zakat → Harvest zakat* (`/zakat/harvest`) works out zakat on one crop. The result is calculated
on the spot and never saved. A harvest has no hawl, so it is not part of `Zakat::Calculator`.

The inputs are:

- the harvest in kilograms;
- the user's ownership share in percent (default 100);
- how the land was watered:
  - `natural`: rain, rivers or springs;
  - `costly`: wells, pumps or bought water.

`Zakat::Harvest` validates the inputs, then works out:

- `share_kg = harvest_kg × ownership_percent / 100`;
- `rate = harvest_rule.rate_for(irrigation)`;
- `due_kg = share_kg × rate`, or zero when `below_nisab?`.

The madhhab supplies the rule as a `Zakat::Madhhab::HarvestRule` (`rates`, `nisab_kg`,
`evidence`), so a new madhhab only needs to define `harvest_rule`. The Hanafi rule is:

- 10% for natural watering and 5% for costly watering;
- `nisab_kg: nil`, because Abu Hanifa sets no nisab: any amount is zakatable;
- evidence: Bukhari 1483 and Dar al-Ifta Egypt 15610.

The page also notes the parts the user must judge for themselves:

- mixed watering follows the method used for most of the season;
- land that pays kharaj owes no tenth;
- the two companions' 5-awsuq (about 653 kg) nisab;
- the dispute over deducting costs.

See the "Crops" section of [zakat-rulings.md](../zakat/zakat-rulings.md).

## Demo

`bin/rails demo_data:zakat` sets up the zakat demo on the demo user from `config/demo.yml`
(override with `DEMO_EMAIL`), after `bin/rails demo_data:default`. `Demo::ZakatGenerator` turns
zakat on, sets religion to Islam, and makes the review ask one of each kind of question:

| Question | Account |
| --- | --- |
| Pick the kind of an unclear Other Asset | Jewelry Collection |
| "Other / not sure" with a description, then **Suggest type** | Money with Khaled |
| Intention: held to sell? | Land plot |
| Shares, after the review | Ally Online Checking, shared with the other family member |

Running it again clears the answers and kinds chosen, so it can be run before each
presentation. Log out and in again afterwards: the review shows once per session. The zakat
page needs a gold price (XAU/USD) on the due date, and Suggest type needs `GEMINI_API_KEY`.

## Adding or changing a rule

1. Add or update the row in `docs/zakat/zakat-rulings.md`, with its source and status.
2. Add the source to `config/zakat/sources.yml`, with every spelling it is cited by.
3. Change the madhhab's rule set and cite the source in the rule's evidence text.
4. Add a model test next to the existing ones in `test/models/zakat/`.

Rows marked `NEEDS_SCHOLAR` are never auto-calculated. Show them to the user to decide.

## Tests

- Models: `test/models/zakat/`. Controllers: `test/controllers/zakat/` and
  `test/controllers/zakat_controller_test.rb`.
- Controller tests set both gate preferences, for example:
  `@user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam", "zakat" => { "enabled" => true, ... } })`.
- AI tests stub the transport (`test/support/ai_test_helper.rb`) and never call Gemini.
  `test/models/ai/routes_test.rb` and the router tests list `classify_asset` in their exact route
  lists.
