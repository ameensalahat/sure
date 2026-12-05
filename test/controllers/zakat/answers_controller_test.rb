require "test_helper"

class Zakat::AnswersControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: { "preview_features_enabled" => true, "zakat" => { "enabled" => true } })
    @family = @user.family
    @house = @family.accounts.create!(name: "House", accountable: Property.new, balance: 1, currency: "USD", owner: @user)
  end

  test "saves an answer for an owned account" do
    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: @house.id, value: "no" } }

    assert_redirected_to zakat_path
    assert_equal I18n.t("zakat.answers.update.success"), flash[:notice]
    assert_equal "no", settings.answer_for(:hold_to_sell, account: @house)
  end

  test "a blank value clears the answer" do
    Zakat::Settings.new(@user).answer!(:hold_to_sell, account: @house, value: "yes")

    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: @house.id, value: "" } }

    assert_nil settings.answer_for(:hold_to_sell, account: @house)
  end

  test "saves a per-holding answer only for a security the account holds" do
    brokerage = @family.accounts.create!(name: "Brokerage", accountable: Investment.new, balance: 1, currency: "USD", owner: @user)
    held = Security.create!(ticker: "ZA#{SecureRandom.hex(2).upcase}")
    other = Security.create!(ticker: "ZB#{SecureRandom.hex(2).upcase}")
    Holding.create!(account: brokerage, security: held, date: Date.current, qty: 1, price: 1, amount: 1, currency: "USD")

    patch zakat_answers_url, params: { zakat_answer: { question_key: "share_intent", account_id: brokerage.id, security_id: held.id, value: "trading" } }
    assert_equal "trading", settings.answer_for(:share_intent, account: brokerage, security: held)

    patch zakat_answers_url, params: { zakat_answer: { question_key: "share_intent", account_id: brokerage.id, security_id: other.id, value: "trading" } }
    assert_equal I18n.t("zakat.answers.update.invalid"), flash[:alert]
    assert_nil settings.answer_for(:share_intent, account: brokerage, security: other)
  end

  test "a co-owner can answer for their share; a mere viewer cannot" do
    theirs = @family.accounts.create!(name: "Shared house", accountable: Property.new, balance: 1, currency: "USD", owner: users(:family_member))

    AccountShare.create!(account: theirs, user: @user, permission: "read_only")
    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: theirs.id, value: "yes" } }
    assert_equal I18n.t("zakat.answers.update.invalid"), flash[:alert]

    AccountOwnership.create!(account: theirs, user: @user, percent: 50)
    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: theirs.id, value: "yes" } }
    assert_equal "yes", settings.answer_for(:hold_to_sell, account: theirs)
  end

  test "rejects unknown questions and values outside the options" do
    [ { question_key: "crypto_ruling", value: "yes" }, { question_key: "hold_to_sell", value: "maybe" } ].each do |attrs|
      patch zakat_answers_url, params: { zakat_answer: attrs.merge(account_id: @house.id) }
      assert_equal I18n.t("zakat.answers.update.invalid"), flash[:alert]
    end

    assert_nil @user.reload.preferences.dig("zakat", "answers")
  end

  test "keeps a description only for an other asset answered other" do
    box = @family.accounts.create!(name: "Box", accountable: OtherAsset.new, balance: 1, currency: "USD", owner: @user)

    patch zakat_answers_url, params: { zakat_answer: { question_key: "other_asset_kind", account_id: box.id, value: "other", description: "Shop share" } }
    assert_equal [ "other", "Shop share" ], [ settings.other_asset_kind(box), settings.answer_for(:other_asset_description, account: box) ]

    patch zakat_answers_url, params: { zakat_answer: { question_key: "other_asset_kind", account_id: box.id, value: "trade_goods", description: "ignored" } }
    assert_equal [ "trade_goods", nil ], [ settings.other_asset_kind(box), settings.answer_for(:other_asset_description, account: box) ]
  end

  test "sends users who have not turned zakat on to the settings" do
    @user.update!(preferences: { "preview_features_enabled" => true })

    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: @house.id, value: "no" } }

    assert_redirected_to edit_zakat_settings_path
    assert_nil settings.answer_for(:hold_to_sell, account: @house)
  end

  test "redirects users without preview access" do
    @user.update!(preferences: { "zakat" => { "enabled" => true } })

    patch zakat_answers_url, params: { zakat_answer: { question_key: "hold_to_sell", account_id: @house.id, value: "no" } }

    assert_redirected_to root_path
  end

  private
    def settings
      Zakat::Settings.new(@user.reload)
    end
end
