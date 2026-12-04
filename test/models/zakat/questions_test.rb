require "test_helper"

class Zakat::QuestionsTest < ActiveSupport::TestCase
  setup do
    @user = users(:family_admin)
    @user.update!(preferences: {})
    @family = @user.family
    @settings = Zakat::Settings.new(@user)
    @house = account!(Property.new, "House")
    @other = account!(OtherAsset.new, "Box")
    @brokerage = account!(Investment.new(subtype: "brokerage"), "Brokerage")
    security = Security.create!(ticker: "ZQ#{SecureRandom.hex(2).upcase}", name: "Zakat Co", asset_sub_class: "stock")
    Holding.create!(account: @brokerage, security: security, date: Date.current, qty: 1, price: 50, amount: 50, currency: "USD")
    @security = security
  end

  test "lists one question per account or holding, unanswered ones as pending" do
    questions = registry.all

    assert_equal [ [ :hold_to_sell, @house, nil ], [ :other_asset_kind, @other, nil ], [ :share_intent, @brokerage, @security ] ],
      questions.map { |question| [ question.key, question.account, question.security ] }
    assert_equal questions, registry.pending
  end

  test "an answered question stays listed with its answer but is not pending" do
    @settings.answer!(:hold_to_sell, account: @house, value: "no")

    house = registry.all.find { |question| question.account == @house }
    assert_equal "no", house.answer
    assert house.answered?
    assert_not_includes registry.pending.map(&:account), @house
  end

  test "follow-up questions appear once the kind is chosen" do
    @settings.answer!(:other_asset_kind, account: @other, value: "gold")

    keys = registry.all.select { |question| question.account == @other }.map(&:key)
    assert_equal [ :other_asset_kind, :metal_intent ], keys
    assert_equal [ :metal_intent ], registry.pending.select { |question| question.account == @other }.map(&:key)
  end

  test "options carry values and i18n keys that exist" do
    registry.all.each do |question|
      assert_equal Zakat::Questions::OPTIONS.fetch(question.key), question.options.map { |option| option[:value] }
      question.options.each { |option| assert I18n.exists?(option[:label_key]), option[:label_key] }
      assert I18n.exists?("zakat.answers.questions.#{question.key}.label")
    end
  end

  test "the description of an other asset is its note" do
    @settings.answer!(:other_asset_kind, account: @other, value: "other")
    @settings.answer!(Zakat::Questions::DESCRIPTION_KEY, account: @other, value: "Shares in a family shop")

    question = registry.all.find { |candidate| candidate.account == @other }
    assert_equal [ "other", "Shares in a family shop" ], [ question.answer, question.note ]
  end

  test "only the given accounts are asked about" do
    assert_equal [ @house ], Zakat::Questions.new(user: @user, family: @family, accounts: [ @house ]).all.map(&:account)
  end

  test "checks an answer against the question's options" do
    assert Zakat::Questions.valid_answer?(:hold_to_sell, "yes")
    assert_not Zakat::Questions.valid_answer?(:hold_to_sell, "maybe")
    assert_not Zakat::Questions.valid_answer?(:crypto_ruling, "yes")
    assert_equal :share_intent, Zakat::Questions.key_for("share_intent")
    assert_nil Zakat::Questions.key_for("deposit_ruling")
  end

  private
    def registry
      Zakat::Questions.new(user: @user.reload, family: @family, accounts: [ @house, @other, @brokerage ])
    end

    def account!(accountable, name)
      @family.accounts.create!(name: name, accountable: accountable, balance: 100, currency: "USD", owner: @user)
    end
end
