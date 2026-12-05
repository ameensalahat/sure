# Sets up a demo user's zakat so the review shows one of each kind of question: the kind of an
# unclear Other Asset, "Other / not sure" for the AI suggestion, the intention for land, and,
# after the review, the shares of one account shared with another member. Running it again puts
# the scenario back as it was, answers included.
class Demo::ZakatGenerator
  LAND = "Land plot".freeze
  JEWELRY = "Jewelry Collection".freeze
  LOAN = "Money with Khaled".freeze
  SHARED = "Ally Online Checking".freeze

  attr_reader :user, :family, :today

  def initialize(user, today: Date.current)
    @user = user
    @family = user.family
    @today = today
  end

  # The settings date is one lunar year and a few weeks back, so the current due date has
  # passed and the result is final rather than an estimate.
  def zakat_date
    today - Zakat::Config.lunar_year_days - 46
  end

  # Inside stale_value_days of the due date, so the values are not flagged as old.
  def opening_date
    due_date - 60
  end

  def due_date
    Zakat::DueDates.new(anchor: zakat_date, today: today).current
  end

  def generate!
    land = account!(LAND, Property.new, 60_000)
    jewelry = account!(JEWELRY, OtherAsset.new, 2_000)
    loan = account!(LOAN, OtherAsset.new, 1_500)
    [ jewelry, loan ].each { |account| account.update!(subtype: nil) }
    shared = share_with_member!

    confirm_other_splits!(except: shared)
    reset_preferences!(except: shared)

    { accounts: [ land, jewelry, loan ], shared: shared, due_date: due_date }
  end

  private
    # A Property's or Other Asset's value is its valuation, so each account gets one opening
    # valuation before the due date and its balances are rebuilt from it.
    def account!(name, accountable, value)
      account = family.accounts.find_by(name: name)
      account ||= Account.create_and_sync({ family: family, owner: user, name: name, balance: value, currency: "USD", accountable: accountable },
        skip_initial_sync: true, opening_balance_date: opening_date)

      first = account.entries.valuations.order(:date).first
      if first.nil?
        result = Account::OpeningBalanceManager.new(account).set_opening_balance(balance: value, date: opening_date)
        raise result.error if result.error
      elsif first.date != opening_date
        first.update!(date: opening_date)
      end
      Balance::Materializer.new(account.reload, strategy: :forward).materialize_balances
      account
    end

    def share_with_member!
      account = family.accounts.find_by(name: SHARED, owner: user)
      member = family.users.where.not(id: user.id).first
      return unless account && member

      AccountShare.find_or_create_by!(account: account, user: member) do |share|
        share.permission = "read_only"
        share.include_in_finances = true
      end
      account
    end

    # Family sharing shares every account, so the others are confirmed as all the user's:
    # only the shared demo account asks for shares.
    def confirm_other_splits!(except:)
      ownership = Zakat::Ownership.new(user: user, family: family)
      family.accounts.where(owner: user).where.not(id: except&.id).find_each do |account|
        ownership.confirm_split!(account, {}) if ownership.needs_split?(account)
      end
      user.reload
    end

    def reset_preferences!(except:)
      preferences = (user.preferences || {}).deep_dup
      preferences["preview_features_enabled"] = true
      preferences["religion"] = "islam"
      preferences.delete("zakat")
      preferences[Zakat::Ownership::MARKER_KEY]&.delete(except.id.to_s) if except
      # The AI chat panel only takes room from the zakat pages during a demo.
      user.update!(preferences: preferences, show_ai_sidebar: false)

      Zakat::Settings.new(user.reload).update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: zakat_date)
    end
end
