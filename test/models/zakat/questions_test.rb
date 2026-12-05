require "test_helper"

class Zakat::QuestionsTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @user.update!(preferences: {})
    @family = @user.family
    @zakat_date = Date.current - 1.day
    @settings = Zakat::Settings.new(@user)
    @settings.update!(enabled: true, madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: @zakat_date)
    @house = account!(Property.new, "House")
    @other = account!(OtherAsset.new, "Box")
    @brokerage = account!(Investment.new(subtype: "brokerage"), "Brokerage")
    @security = Security.create!(ticker: "ZQ#{SecureRandom.hex(2).upcase}", name: "Zakat Co", asset_sub_class: "stock")
    Holding.create!(account: @brokerage, security: @security, date: @zakat_date, qty: 1, price: 50, amount: 50, currency: "USD")
  end

  test "the review lists every question, the kind first, with suggestions for never-answered homes" do
    review = registry.review

    assert_equal [ [ :other_asset_kind, @other, nil ], [ :hold_to_sell, @house, nil ], [ :share_intent, @brokerage, @security ] ],
      review.map { |question| [ question.key, question.account, question.security ] }
    assert_equal [ nil, "no", nil ], review.map(&:suggested)
    assert_equal [ nil, nil, nil ], review.map(&:answer)
  end

  test "an answered question stays in the review with its answer and no suggestion, and leaves pending" do
    @settings.answer!(:hold_to_sell, account: @house, value: "yes")

    house = registry.review.find { |question| question.account == @house }
    assert_equal [ "yes", nil ], [ house.answer, house.suggested ]
    assert_equal [ :other_asset_kind, :share_intent ], registry.pending.map(&:key)
  end

  test "vehicles and work equipment are suggested no; belongings are not" do
    car = account!(Vehicle.new, "Car")
    tools = account!(OtherAsset.new(subtype: "work_equipment"), "Tools")
    watch = account!(OtherAsset.new(subtype: "belongings"), "Watch")

    suggested = registry(car, tools, watch).review.to_h { |question| [ question.account.name, question.suggested ] }
    assert_equal({ "Car" => "no", "Tools" => "no", "Watch" => nil }, suggested)
  end

  test "under Hanafi there is no metal or repayment question, and none for cash, pensions, insurance or debts" do
    gold = account!(OtherAsset.new(subtype: "gold_silver"), "Gold")
    loan = account!(OtherAsset.new(subtype: "receivable"), "Loan to Ali")
    others = [
      account!(Depository.new(subtype: "checking"), "Checking"),
      account!(Investment.new(subtype: "pension"), "Pension"),
      account!(Investment.new(subtype: "life_insurance"), "Policy"),
      account!(CreditCard.new, "Visa"),
      account!(Loan.new, "Mortgage")
    ]

    assert_empty registry(gold, loan, *others).review
    assert_includes registry(gold).all.map(&:key), :metal_intent
  end

  test "follow-up questions appear once the kind is chosen" do
    @settings.answer!(:other_asset_kind, account: @other, value: "belongings")

    assert_equal [ :other_asset_kind, :hold_to_sell ], registry(@other).review.map(&:key)
  end

  test "the kind set on the account is not asked; with none, the user's answer or the review decides" do
    @other.accountable.update!(subtype: "trade_goods")
    assert_empty registry(@other).review

    @other.accountable.update!(subtype: nil)
    @settings.answer!(:other_asset_kind, account: @other, value: "trade_goods")
    assert_equal [ [ :other_asset_kind, "trade_goods" ] ], registry(@other).review.map { |question| [ question.key, question.answer ] }
  end

  test "Phase 3 gold and silver answers read as gold or silver" do
    @settings.answer!(:other_asset_kind, account: @other, value: "silver")

    assert_equal "gold_silver", registry(@other).review.first.answer
  end

  test "an other asset of kind other asks for its description" do
    @other.accountable.update!(subtype: "other")
    @settings.answer!(:other_asset_other, account: @other, value: "Shares in a friend's shop")

    question = registry(@other).review.sole
    assert_equal [ :other_asset_other, "Shares in a friend's shop" ], [ question.key, question.answer ]
    assert_empty registry(@other).pending
  end

  test "an account opened after the zakat date gets no question" do
    late = @family.accounts.create!(name: "New car", accountable: Vehicle.new, balance: 100, currency: "USD", owner: @user)
    late.balances.create!(date: Date.current, balance: 100, cash_balance: 0, currency: "USD")

    assert_empty registry(late).review
  end

  test "only the given accounts are asked about" do
    assert_equal [ @house ], registry(@house).review.map(&:account)
  end

  test "save! stores the whole review in one call" do
    registry.save!(
      "hold_to_sell" => { @house.id => "no" },
      "other_asset_kind" => { @other.id => "other" },
      "other_asset_other" => { @other.id => "A painting" },
      "share_intent" => { "#{@brokerage.id}:#{@security.id}" => "trading" }
    )

    settings = Zakat::Settings.new(@user.reload)
    assert_equal "no", settings.answer_for(:hold_to_sell, account: @house)
    assert_equal "other", settings.answer_for(:other_asset_kind, account: @other)
    assert_equal "A painting", settings.answer_for(:other_asset_other, account: @other)
    assert_equal "trading", settings.answer_for(:share_intent, account: @brokerage, security: @security)
  end

  test "save! saves nothing when one answer is invalid" do
    [
      { "hold_to_sell" => { @house.id => "maybe" } },
      { "metal_intent" => { @house.id => "wear" } },
      { "hold_to_sell" => { @other.id => "no" } },
      { "share_intent" => { "#{@brokerage.id}:#{SecureRandom.uuid}" => "trading" } },
      { "nonsense" => { @house.id => "no" } },
      { "other_asset_other" => { @other.id => "x" * 501 } }
    ].each do |bad|
      assert_raises(ArgumentError, bad.inspect) { registry.save!({ "share_intent" => { "#{@brokerage.id}:#{@security.id}" => "trading" } }.merge(bad)) }
    end

    assert_nil Zakat::Settings.new(@user.reload).answer_for(:share_intent, account: @brokerage, security: @security)
  end

  test "save! with a blank value clears the answer" do
    @settings.answer!(:hold_to_sell, account: @house, value: "yes")
    registry.save!("hold_to_sell" => { @house.id => "" })

    assert_nil Zakat::Settings.new(@user.reload).answer_for(:hold_to_sell, account: @house)
  end

  test "after the first year the review asks about accounts as of the current due date" do
    first_date = @zakat_date - Zakat::Config.lunar_year_days
    @settings.update!(zakat_date: first_date)
    newer = @family.accounts.create!(name: "Newer box", accountable: OtherAsset.new, balance: 100, currency: "USD", owner: @user)
    newer.balances.create!(date: first_date + 30, balance: 100, cash_balance: 0, currency: "USD")

    assert_includes registry(newer).review.map(&:account), newer
  end

  test "answering the kind writes the account's subtype when the user may edit it" do
    registry(@other).save!("other_asset_kind" => { @other.id => "trade_goods" })

    assert_equal "trade_goods", @other.reload.subtype
  end

  test "a read-only member's kind is stored for them only" do
    member = users(:family_member)
    member.update!(preferences: { "zakat" => { "enabled" => true, "zakat_date" => @zakat_date.iso8601 } })
    AccountShare.create!(account: @other, user: member, permission: "read_only", include_in_finances: true)
    @other.ownership.replace!(member.id => 50)

    Zakat::Questions.new(user: member, family: @family, accounts: [ @other ]).save!("other_asset_kind" => { @other.id => "trade_goods" })

    assert_nil @other.reload.subtype
    assert_equal "trade_goods", Zakat::Settings.new(member.reload).answer_for(:other_asset_kind, account: @other)
    assert_nil Zakat::Settings.new(@user.reload).answer_for(:other_asset_kind, account: @other)
  end

  test "co-owners answer independently" do
    member = users(:family_member)
    member.update!(preferences: { "zakat" => { "enabled" => true, "zakat_date" => @zakat_date.iso8601 } })
    AccountShare.create!(account: @house, user: member, permission: "full_control", include_in_finances: true)

    registry(@house).save!("hold_to_sell" => { @house.id => "yes" })
    Zakat::Questions.new(user: member, family: @family, accounts: [ @house ]).save!("hold_to_sell" => { @house.id => "no" })

    assert_equal "yes", Zakat::Settings.new(@user.reload).answer_for(:hold_to_sell, account: @house)
    assert_equal "no", Zakat::Settings.new(member.reload).answer_for(:hold_to_sell, account: @house)
  end

  private
    def registry(*accounts)
      accounts = [ @house, @other, @brokerage ] if accounts.empty?
      Zakat::Questions.new(user: @user.reload, family: @family, accounts: accounts)
    end

    def account!(accountable, name)
      account = @family.accounts.create!(name: name, accountable: accountable, balance: 100, currency: "USD", owner: @user)
      account.balances.create!(date: @zakat_date - 30, balance: 100, cash_balance: 0, currency: "USD")
      account
    end
end
