require "test_helper"

class Zakat::AnswersControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @zakat_date = Date.current - 1.day
    @user.update!(preferences: { "preview_features_enabled" => true,
                                 "religion" => "islam", "zakat" => { "enabled" => true, "madhhab" => "hanafi", "zakat_date" => @zakat_date.iso8601 } })
    @family = @user.family
    @house = account!(Property.new, "House")
    @box = account!(OtherAsset.new, "Box")
  end

  test "saves the whole review in one request" do
    patch zakat_answers_url, params: { zakat_review: { answers: {
      hold_to_sell: { @house.id => "no" }, other_asset_kind: { @box.id => "other" }, other_asset_other: { @box.id => "A painting" }
    } } }

    assert_redirected_to zakat_url
    assert_equal "no", settings.answer_for(:hold_to_sell, account: @house)
    assert_equal "other", settings.answer_for(:other_asset_kind, account: @box)
    assert_equal "A painting", settings.answer_for(:other_asset_other, account: @box)
    assert_equal "other", @box.reload.subtype
  end

  test "an invalid answer saves nothing" do
    patch zakat_answers_url, params: { zakat_review: { answers: {
      hold_to_sell: { @house.id => "no" }, other_asset_kind: { @box.id => "spaceship" }
    } } }

    assert_redirected_to zakat_url
    assert_equal I18n.t("zakat.answers.update.invalid"), flash[:alert]
    assert_nil settings.answer_for(:hold_to_sell, account: @house)
  end

  test "a co-owner can answer for their share; a viewer without a share cannot" do
    other_user = users(:family_member)
    theirs = @family.accounts.create!(name: "Their car", accountable: Vehicle.new, balance: 1, currency: "USD", owner: other_user)
    theirs.balances.create!(date: @zakat_date - 30, balance: 1, cash_balance: 0, currency: "USD")
    AccountShare.create!(account: theirs, user: @user, permission: "read_only", include_in_finances: true)

    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { theirs.id => "no" } } } }
    assert_nil settings.answer_for(:hold_to_sell, account: theirs)

    theirs.ownership.replace!(@user.id => 50)
    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { theirs.id => "no" } } } }
    assert_equal "no", settings.answer_for(:hold_to_sell, account: theirs)
  end

  test "requires preview features and zakat" do
    @user.update!(preferences: { "religion" => "islam", "zakat" => { "enabled" => true } })
    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { @house.id => "no" } } } }
    assert_nil settings.answer_for(:hold_to_sell, account: @house)

    @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam" })
    patch zakat_answers_url, params: { zakat_review: { answers: { hold_to_sell: { @house.id => "no" } } } }
    assert_redirected_to edit_zakat_settings_url
    assert_nil settings.answer_for(:hold_to_sell, account: @house)
  end

  private
    def settings
      Zakat::Settings.new(@user.reload)
    end

    def account!(accountable, name)
      account = @family.accounts.create!(name: name, accountable: accountable, balance: 1, currency: "USD", owner: @user)
      account.balances.create!(date: @zakat_date - 30, balance: 1, cash_balance: 0, currency: "USD")
      account
    end
end
