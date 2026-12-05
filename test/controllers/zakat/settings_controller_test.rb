require "test_helper"

class Zakat::SettingsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true, "religion" => "islam"))
    @gold = accounts(:other_asset)
  end

  test "redirects users without preview access" do
    @user.update!(preferences: @user.preferences.merge("preview_features_enabled" => false))

    get edit_zakat_settings_url

    assert_redirected_to root_path
  end

  test "edit shows the settings form with no price fields" do
    stub_settings

    get edit_zakat_settings_url

    assert_response :success
    assert_select "select[name=?]", "zakat_settings[madhhab]"
    assert_select "select[name=?]", "zakat_settings[nisab_basis]"
    assert_select "select[name=?]", "zakat_settings[accounts][#{@gold.id}]"
    assert_select "input[name*=price]", count: 0
  end

  test "without a zakat date the form fills in the suggested one, without saving it" do
    suggestion = Zakat::FirstZakatDate::Suggestion.new(start_date: Date.new(2025, 1, 1), zakat_date: Date.new(2025, 12, 21), complete: true)
    Zakat::FirstZakatDate.any_instance.stubs(:suggestion).returns(suggestion)

    get edit_zakat_settings_url

    assert_select "input[name='zakat_settings[zakat_date]'][value='2025-12-21']"
    assert_includes response.body, I18n.t("zakat.settings.edit.suggested_date",
      date: I18n.l(Date.new(2025, 12, 21), format: :long), start: I18n.l(Date.new(2025, 1, 1), format: :long))
    assert_nil Zakat::Settings.new(@user.reload).zakat_date
  end

  test "without a zakat date or a suggestion the field stays empty" do
    Zakat::FirstZakatDate.any_instance.stubs(:suggestion).returns(nil)

    get edit_zakat_settings_url

    assert_select "input[name='zakat_settings[zakat_date]']:not([value])"
  end

  test "with a zakat date there is no suggestion and the saved date is kept" do
    Zakat::Settings.new(@user).update!(zakat_date: Date.new(2026, 6, 1))
    Zakat::FirstZakatDate.any_instance.expects(:suggestion).never

    get edit_zakat_settings_url

    assert_response :success
    assert_select "input[name='zakat_settings[zakat_date]'][value='2026-06-01']"
  end

  test "update saves the settings, keeping only owned accounts" do
    other = Account.create!(family: families(:empty), name: "Not mine", accountable: OtherAsset.new, currency: "USD", balance: 0)

    patch zakat_settings_url, params: { zakat_settings: {
      enabled: "1", madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: "2026-06-01",
      accounts: { @gold.id => "gold", other.id => "silver" }
    } }

    assert_redirected_to zakat_path
    settings = Zakat::Settings.new(@user.reload)
    assert settings.enabled?
    assert_equal "gold_85g", settings.nisab_basis
    assert_equal Date.new(2026, 6, 1), settings.zakat_date
    assert_equal "gold", settings.metal_for(@gold)
    assert_equal({ @gold.id.to_s => { "metal" => "gold" } }, @user.preferences.dig("zakat", "accounts"))
  end

  test "a blank metal choice unmarks the account" do
    Zakat::Settings.new(@user).update!(accounts: { @gold.id.to_s => { metal: "gold" } })

    patch zakat_settings_url, params: { zakat_settings: { enabled: "1", madhhab: "hanafi", accounts: { @gold.id => "" } } }

    assert_nil Zakat::Settings.new(@user.reload).metal_for(@gold)
  end

  test "invalid settings go back to the form" do
    patch zakat_settings_url, params: { zakat_settings: { enabled: "1", madhhab: "nope" } }

    assert_redirected_to edit_zakat_settings_path
    assert_match "nope", flash[:alert]
    assert_not Zakat::Settings.new(@user.reload).enabled?
  end

  private
    def stub_settings
      Zakat::Settings.any_instance.stubs(enabled?: true, madhhab: "hanafi", nisab_basis: "gold_85g",
        zakat_date: Date.new(2026, 6, 1), metal_for: "gold")
    end
end
