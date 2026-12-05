module Zakat
  module Madhhab
    class Hanafi
      # Which part of an account counts toward zakat under the Hanafi school.
      # RULES are matched top to bottom; the first match wins. Each rule lists
      # the lines it produces. Evidence cites the source or the zakat-rulings.md
      # section it rests on.
      class AccountRules
        # Locked until received: the owner cannot reach it before retirement.
        LOCKED_PENSION_SUBTYPES = %w[pension retirement epf super smsf workplace_pension_uk].freeze
        # Interest-bearing schemes and bonds: the capital is owned, the interest is not.
        INTEREST_SCHEME_SUBTYPES = %w[
          ppf nsc kvp scss pomis fd rd ssy
          g_sec sdl corporate_bond infrastructure_bond tax_free_bond
        ].freeze
        # US / UK / Canada / EU retirement plans: ruling open (zakat-rulings.md, items not calculated).
        RETIREMENT_PLAN_SUBTYPES = %w[
          401k roth_401k 403b 457b tsp ira roth_ira sep_ira simple_ira
          sipp lisa
          rrsp dpsp prpp lira rrif lif lrif prif rlif
          pillar_3a riester
        ].freeze
        # Custodial accounts that legally belong to a child: Sure has no ages.
        CHILD_SUBTYPES = %w[ugma utma].freeze
        # Deposits where conventional interest is removed and purified.
        DEPOSIT_SUBTYPES = [ "checking", "savings", "cd", "money_market", "" ].freeze

        RULES = [
          {
            account_type: "Depository", subtypes: %w[cash],
            lines: [ { treatment: :zakatable, amount: :balance } ],
            evidence: "IIFA 21 (9/3): paper money takes the rulings of gold and silver, so cash is zakatable"
          },
          {
            account_type: "Depository", subtypes: %w[hsa],
            lines: [ { treatment: :needs_answer, question_key: :hsa_ruling } ],
            evidence: "Items not calculated: hsa"
          },
          {
            account_type: "Depository", subtypes: DEPOSIT_SUBTYPES, islamic: true,
            lines: [ { treatment: :zakatable, amount: :balance, reason: :islamic_institution } ],
            evidence: "IIFA 10 (10/2): Islamic banking is endorsed; the balance, profit included, is zakatable"
          },
          {
            account_type: "Depository", subtypes: DEPOSIT_SUBTYPES, interest: true,
            lines: [
              { treatment: :zakatable, amount: :balance_less_interest },
              { treatment: :purify, amount: :outstanding_interest, part: :interest, reason: :conventional_interest }
            ],
            evidence: "IIFA 10 (10/2): interest is not owned and is given away in full"
          },
          {
            account_type: "Depository",
            lines: [ { treatment: :needs_answer, question_key: :bank_type } ],
            evidence: "Hard rule: no matching rule means needs_answer"
          },
          {
            account_type: "Investment", subtypes: %w[gold gold_etf gold_mf],
            lines: [ { treatment: :zakatable, amount: :balance } ],
            evidence: "AAOIFI Standard 57: gold, gold ETFs and gold funds backed by real gold count as gold"
          },
          {
            account_type: "Investment", subtypes: LOCKED_PENSION_SUBTYPES,
            lines: [ { treatment: :exempt, amount: :balance, reason: :locked_until_received } ],
            evidence: "IslamQA 252545: locked pension is not zakatable until received"
          },
          {
            account_type: "Investment", subtypes: %w[life_insurance],
            lines: [ { treatment: :exempt, amount: :balance, reason: :haram_product } ],
            evidence: "IIFA 9 (9/2): conventional insurance is not permitted"
          },
          {
            account_type: "Investment", subtypes: INTEREST_SCHEME_SUBTYPES, interest: true,
            lines: [
              { treatment: :zakatable, amount: :balance_less_interest },
              { treatment: :purify, amount: :outstanding_interest, part: :interest, reason: :conventional_interest }
            ],
            evidence: "IIFA 10 (10/2); IIFA 62: capital is zakatable, interest is purified"
          },
          {
            account_type: "Investment", subtypes: %w[sgb],
            lines: [ { treatment: :needs_answer, question_key: :sgb_ruling } ],
            evidence: "Items not calculated: SGB"
          },
          {
            account_type: "Investment", subtypes: %w[hsa],
            lines: [ { treatment: :needs_answer, question_key: :hsa_ruling } ],
            evidence: "Items not calculated: hsa"
          },
          {
            account_type: "Investment", subtypes: RETIREMENT_PLAN_SUBTYPES,
            lines: [ { treatment: :needs_answer, question_key: :retirement_plan_ruling } ],
            evidence: "Items not calculated: US/UK/Canada/EU retirement plans"
          },
          {
            account_type: "Investment", subtypes: CHILD_SUBTYPES,
            lines: [ { treatment: :needs_answer, question_key: :child_wealth } ],
            evidence: "Items not calculated: child's wealth (Sure has no ages)"
          },
          {
            account_type: "Investment",
            lines: [
              { treatment: :zakatable, amount: :cash_less_interest, part: :cash },
              { treatment: :purify, amount: :outstanding_interest, part: :interest, reason: :conventional_interest },
              { treatment: :zakatable, amount: :precious_metal_holdings, part: :precious_metal_holdings },
              { per_holding: true },
              { treatment: :needs_answer, amount: :remaining_holdings, part: :remaining_holdings, question_key: :holding_intent }
            ],
            evidence: "Securities: cash and precious metal are zakatable, interest received is purified (IIFA 10 (10/2)); other holdings depend on intention"
          },
          {
            account_type: "Crypto",
            lines: [
              { treatment: :zakatable, amount: :cash_balance, part: :cash },
              { treatment: :needs_answer, amount: :remaining_holdings, part: :remaining_holdings, question_key: :crypto_ruling }
            ],
            evidence: "IIFA 237 (8/24); Dar al-Ifta Egypt 4205; IslamQA 505892: the ruling on crypto is disputed, so holdings wait for an answer"
          },
          # Other Asset: the kind comes from Settings#other_asset_kind (account subtype, then the answer).
          {
            account_type: "OtherAsset", answers: { other_asset_kind: %w[gold_silver gold silver] }, asks: %i[other_asset_kind metal_intent],
            lines: [ { treatment: :zakatable, amount: :balance, question_key: :metal_intent } ],
            evidence: "IslamQA 221758: Hanafi count all gold and silver, worn, saved or for sale"
          },
          # Hanafi: zakat on money owed to you is paid once it is received, for
          # every past year, whether or not the debtor can pay now. The
          # repayment answer is still asked and stored for other madhhabs.
          {
            account_type: "OtherAsset", answers: { other_asset_kind: %w[receivable cheque] },
            asks: %i[other_asset_kind repayment_expected],
            lines: [ { treatment: :exempt, amount: :balance, reason: :due_when_received, question_key: :repayment_expected } ],
            evidence: "zakat-rulings.md, debt owed to the user (Hanafi): paid when received, for all past years; IIFA 1 (1/2); IslamOnline (zakat on debts)"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "deposit" }, asks: %i[other_asset_kind],
            lines: [ { treatment: :needs_answer, question_key: :deposit_ruling } ],
            evidence: "Items not calculated: refundable deposit (not verified)"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "trade_goods" }, asks: %i[other_asset_kind],
            lines: [ { treatment: :zakatable, amount: :balance, reason: :trade_goods } ],
            evidence: "IslamQA 130487; Dar al-Ifta 456: goods held for resale are zakatable at their value"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "belongings", hold_to_sell: "yes" }, asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :zakatable, amount: :balance, reason: :held_for_sale, question_key: :hold_to_sell } ],
            evidence: "IslamQA 130487: what is held to sell is trade goods"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "belongings", hold_to_sell: "no" }, asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :exempt, amount: :balance, reason: :personal_use, question_key: :hold_to_sell } ],
            evidence: "Bukhari 1464: no zakat on what is kept for personal use"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "belongings" }, asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :needs_answer, question_key: :hold_to_sell } ],
            evidence: "Bukhari 1464; IslamQA 130487: depends on whether it is held to sell"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "work_equipment", hold_to_sell: "yes" },
            asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :zakatable, amount: :balance, reason: :held_for_sale, question_key: :hold_to_sell } ],
            evidence: "Dar al-Ifta 456; IslamQA 125918: equipment held for sale is trade goods"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "work_equipment", hold_to_sell: "no" },
            asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :exempt, amount: :balance, reason: :work_equipment, question_key: :hold_to_sell } ],
            evidence: "Dar al-Ifta 456; IslamQA 125918: no zakat on equipment used for work"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "work_equipment" }, asks: %i[other_asset_kind hold_to_sell],
            lines: [ { treatment: :needs_answer, amount: :balance, question_key: :hold_to_sell } ],
            evidence: "Dar al-Ifta 456; IslamQA 125918: exempt unless held for sale, so it waits for the review"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "store_credit" }, asks: %i[other_asset_kind],
            lines: [ { treatment: :needs_answer, question_key: :store_credit_ruling } ],
            evidence: "Items not calculated: gift card or store credit (not verified)"
          },
          {
            account_type: "OtherAsset", answers: { other_asset_kind: "other" }, asks: %i[other_asset_kind other_asset_other],
            lines: [ { treatment: :needs_answer, question_key: :other_asset_other } ],
            evidence: "Items not calculated: Other / not sure is never guessed"
          },
          {
            account_type: "OtherAsset", asks: %i[other_asset_kind],
            lines: [ { treatment: :needs_answer, question_key: :other_asset_kind } ],
            evidence: "Account types: OtherAsset (kind unknown)"
          },
          # Property and vehicles: kept for use unless the user holds them to sell.
          {
            account_type: %w[Property Vehicle], answers: { hold_to_sell: "yes" }, asks: %i[hold_to_sell],
            lines: [ { treatment: :zakatable, amount: :balance, reason: :held_for_sale, question_key: :hold_to_sell } ],
            evidence: "IslamQA 130487: what is held to sell is trade goods, at its recorded value"
          },
          {
            account_type: %w[Property Vehicle], answers: { hold_to_sell: "no" }, asks: %i[hold_to_sell],
            lines: [ { treatment: :exempt, amount: :balance, reason: :personal_use, question_key: :hold_to_sell } ],
            evidence: "Bukhari 1464: no zakat on what is kept for use; rent received is already in cash"
          },
          {
            account_type: %w[Property Vehicle], asks: %i[hold_to_sell],
            lines: [ { treatment: :needs_answer, amount: :balance, question_key: :hold_to_sell } ],
            evidence: "Bukhari 1464; IslamQA 130487: depends on whether it is held to sell, so it waits for the review"
          },
          {
            account_type: "CreditCard",
            lines: [ { treatment: :deductible, amount: :balance } ],
            evidence: "Dar al-Ifta Egypt 15928; IIFA 108 (2/12): the Hanafi deduct debts owed to people from zakatable wealth"
          },
          {
            account_type: "OtherLiability",
            lines: [ { treatment: :deductible, amount: :balance } ],
            evidence: "Dar al-Ifta Egypt 15928: the Hanafi deduct debts owed to people from zakatable wealth"
          },
          {
            account_type: "Loan",
            lines: [ { treatment: :needs_answer, question_key: :loan_deduction } ],
            evidence: "Items not calculated: loan deduction rule open"
          },
          {
            lines: [ { treatment: :needs_answer, question_key: :unknown_account_type } ],
            evidence: "Hard rule: no matching rule means needs_answer"
          }
        ].freeze

        PRECIOUS_METAL = "precious_metal".freeze
        SHARE_SUB_CLASSES = %w[stock etf mutual_fund private_equity].freeze

        # One line per holding, for holdings whose treatment depends on an
        # answer about that holding. First match wins; a holding no rule
        # matches stays in the remaining-holdings line.
        HOLDING_RULES = [
          {
            sub_classes: %w[cash],
            line: { treatment: :zakatable },
            evidence: "IIFA 21 (9/3): cash holdings are money, zakatable at full value"
          },
          {
            sub_classes: %w[bond loan],
            line: { treatment: :zakatable },
            evidence: "IIFA 62 (11/6); IIFA 10 (10/2): the capital is zakatable; interest received is purified with the account's cash"
          },
          {
            sub_classes: SHARE_SUB_CLASSES, answers: { share_intent: "trading" }, asks: %i[share_intent],
            line: { treatment: :zakatable, reason: :trading, question_key: :share_intent },
            evidence: "IIFA 28 (3/4): shares bought to trade are zakatable at market value"
          },
          {
            sub_classes: SHARE_SUB_CLASSES, answers: { share_intent: "long_term" }, asks: %i[share_intent],
            line: { treatment: :needs_answer, question_key: :long_term_share_method },
            evidence: "Items not calculated: long-term shares (IIFA dividends-only vs 25-30% proxy is open)"
          },
          {
            sub_classes: SHARE_SUB_CLASSES, asks: %i[share_intent],
            line: { treatment: :needs_answer, question_key: :share_intent },
            evidence: "IIFA 28 (3/4): shares depend on the intention, never the holding period"
          },
          {
            sub_classes: %w[collectible], answers: { hold_to_sell: "yes" }, asks: %i[hold_to_sell],
            line: { treatment: :zakatable, reason: :held_for_sale, question_key: :hold_to_sell },
            evidence: "IslamQA 130487: what is held to sell is trade goods"
          },
          {
            sub_classes: %w[collectible], answers: { hold_to_sell: "no" }, asks: %i[hold_to_sell],
            line: { treatment: :exempt, reason: :personal_use, question_key: :hold_to_sell },
            evidence: "Bukhari 1464: no zakat on what is kept for personal use"
          },
          {
            sub_classes: %w[collectible], asks: %i[hold_to_sell],
            line: { treatment: :needs_answer, question_key: :hold_to_sell },
            evidence: "Bukhari 1464; IslamQA 130487: depends on whether it is held to sell"
          }
        ].freeze

        attr_reader :settings, :valuation

        # valuation: values on the zakat date (Zakat::Valuation). Amounts are
        # never read from the account's current balance or holdings.
        def initialize(settings, valuation:)
          @settings = settings
          @valuation = valuation
        end

        def classify(account)
          rule = rule_for(account)
          @claimed&.delete(account.id)

          lines = begin
            rule[:lines].flat_map { |spec| build_lines(account, spec, rule[:evidence]) }
          rescue Money::ConversionError
            [ missing_interest_rate_line(account, rule[:evidence]) ]
          end
          # Being left out of reports is the more surprising fact, so it is
          # named first; the purify line still shows any interest found.
          if account.exclude_from_reports?
            lines = lines.map { |line| line.reason ? line : line.with(reason: :excluded_from_reports) }
          end
          rule[:interest] ? mark_interest_found(lines) : lines
        end

        # The user questions the matching rule depends on, as
        # [[question_key, security_or_nil], ...], including answered ones so
        # an answer can be changed.
        def questions(account)
          rule = rule_for(account)
          asked = Array(rule[:asks]).map { |key| [ key, nil ] }
          return asked unless rule[:lines].any? { |spec| spec[:per_holding] }

          asked + per_holding(account).flat_map do |holding, holding_rule|
            Array(holding_rule[:asks]).map { |key| [ key, holding.security ] }
          end
        end

        private
          def matches?(rule, account)
            return false if rule[:account_type] && !Array(rule[:account_type]).include?(account.accountable_type)
            return false if rule[:subtypes] && !rule[:subtypes].include?(account.subtype.to_s)
            return false if rule.key?(:islamic) && rule[:islamic] != Zakat::IslamicInstitutions.islamic?(account)

            answers_match?(rule, account)
          end

          def rule_for(account)
            RULES.find { |candidate| matches?(candidate, account) }
          end

          # A condition is a value or a list of values; an answer that is
          # missing, or not one of them, does not match.
          def answers_match?(rule, account, security = nil)
            (rule[:answers] || {}).all? do |key, expected|
              Array(expected).include?(answer(account, key, security))
            end
          end

          def answer(account, key, security = nil)
            return settings.other_asset_kind(account) if key == :other_asset_kind && security.nil?

            settings.answer_for(key, account: account, security: security)
          end

          # [[holding, holding_rule], ...] for holdings some HOLDING_RULES row
          # matches. Precious metals are always zakatable and never asked about.
          def per_holding(account)
            holdings_on_zakat_date(account).filter_map do |holding|
              sub_class = holding.security&.asset_sub_class
              next if sub_class == PRECIOUS_METAL

              holding_rule = HOLDING_RULES.find do |candidate|
                candidate[:sub_classes].include?(sub_class) && answers_match?(candidate, account, holding.security)
              end
              [ holding, holding_rule ] if holding_rule
            end
          end

          def holding_lines(account)
            per_holding(account).flat_map do |holding, holding_rule|
              claim(account, [ holding ])
              amount, unconvertible = holdings_sum(account, [ holding ])
              next unconvertible.map { |missing| missing_rate_line(account, missing, holding_rule[:evidence]) } if unconvertible.any?

              spec = holding_rule[:line]
              [ Zakat::Line.new(
                account: account, security: holding.security, label: holding_label(account, holding),
                treatment: spec[:treatment], amount: amount, reason: spec[:reason],
                question_key: spec[:question_key], evidence: holding_rule[:evidence]
              ) ]
            end
          end

          # Holdings an earlier line of the same rule already counted, so the
          # remaining-holdings line never counts them twice.
          def claim(account, holdings)
            @claimed ||= Hash.new { |hash, key| hash[key] = [] }
            @claimed[account.id].concat(holdings)
            holdings
          end

          def claimed(account)
            @claimed ? @claimed[account.id] : []
          end

          # Returns the line for this spec, plus a needs_answer line for each
          # holding that has no exchange rate into the account currency.
          # A line whose amount comes out as zero is left out.
          def build_lines(account, spec, evidence)
            return holding_lines(account) if spec[:per_holding]

            amount, unconvertible = spec[:amount] ? amount_for(account, spec[:amount]) : [ nil, [] ]

            lines = []
            unless amount&.zero?
              lines << Zakat::Line.new(
                account: account,
                label: label_for(account, spec[:part]),
                treatment: spec[:treatment],
                amount: amount,
                reason: spec[:reason],
                question_key: spec[:question_key],
                evidence: evidence
              )
            end

            lines + unconvertible.map { |holding| missing_rate_line(account, holding, evidence) }
          end

          def amount_for(account, strategy)
            case strategy
            when :balance then [ valuation.balance(account), [] ]
            when :cash_balance then [ valuation.cash_balance(account), [] ]
            when :precious_metal_holdings then holdings_sum(account, claim(account, precious_metal_holdings(account)))
            when :remaining_holdings then remaining_holdings(account)
            when :outstanding_interest then [ outstanding_interest(account), [] ]
            when :balance_less_interest then [ balance_less_interest(account), [] ]
            when :cash_less_interest then [ cash_less_interest(account), [] ]
            end
          end

          def balance_less_interest(account)
            capital = valuation.balance(account) - outstanding_interest(account)
            capital.negative? ? Money.new(0, account.currency) : capital
          end

          # Interest paid into an investment account sits in its cash.
          def cash_less_interest(account)
            cash = valuation.cash_balance(account) - outstanding_interest(account)
            cash.negative? ? Money.new(0, account.currency) : cash
          end

          # All interest received up to the zakat date and not yet given away.
          def outstanding_interest(account)
            @outstanding_interest ||= {}
            @outstanding_interest[account.id] ||= Zakat::InterestDetector.new(account)
              .outstanding_interest(as_of: valuation.as_of)
          end

          # The zakatable part says whether any interest was taken out of it.
          def mark_interest_found(lines)
            reason = lines.any? { |line| line.treatment == :purify } ? :interest_removed : :no_interest_detected
            lines.map { |line| line.treatment == :zakatable && line.reason.nil? ? line.with(reason: reason) : line }
          end

          # Interest in another currency with no exchange rate: the capital
          # cannot be separated from the interest, so nothing is counted.
          def missing_interest_rate_line(account, evidence)
            Zakat::Line.new(
              account: account,
              label: account.name,
              treatment: :needs_answer,
              amount: valuation.balance(account),
              reason: :missing_exchange_rate,
              question_key: :missing_exchange_rate,
              evidence: evidence
            )
          end

          # An account with no holdings records (e.g. a manually valued crypto
          # wallet) keeps its non-cash value in balance - cash_balance.
          def remaining_holdings(account)
            holdings = holdings_on_zakat_date(account)
            return [ valuation.balance(account) - valuation.cash_balance(account), [] ] if holdings.empty?

            holdings_sum(account, holdings - claimed(account))
          end

          def holdings_sum(account, holdings)
            total = Money.new(0, account.currency)
            unconvertible = []

            holdings.each do |holding|
              total += Money.new(holding.amount, holding.currency).exchange_to(account.currency, date: valuation.as_of)
            rescue Money::ConversionError
              unconvertible << holding
            end

            [ total, unconvertible ]
          end

          def precious_metal_holdings(account)
            holdings_on_zakat_date(account).select { |holding| holding.security&.asset_sub_class == PRECIOUS_METAL }
          end

          def holdings_on_zakat_date(account)
            @holdings ||= {}
            @holdings[account.id] ||= valuation.holdings(account).to_a
          end

          # Amount stays in the holding's own currency: there is no rate to
          # convert it, and this line is not counted.
          def missing_rate_line(account, holding, evidence)
            Zakat::Line.new(
              account: account,
              security: holding.security,
              label: holding_label(account, holding),
              treatment: :needs_answer,
              amount: Money.new(holding.amount, holding.currency),
              reason: :missing_exchange_rate,
              question_key: :missing_exchange_rate,
              evidence: evidence
            )
          end

          def holding_label(account, holding)
            holding.security&.name.presence || holding.security&.ticker || account.name
          end

          def label_for(account, part)
            return account.name unless part

            I18n.t("zakat.line_parts.#{part}", name: account.name, default: "%{name} (#{part.to_s.humanize(capitalize: false)})")
          end
      end
    end
  end
end
