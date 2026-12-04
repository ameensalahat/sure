require "test_helper"

class Zakat::SettingsControllerTest < ActionDispatch::IntegrationTest
  include ZakatRulesStandIns
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: (@user.preferences || {}).merge("preview_features_enabled" => true))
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

  test "update saves through the settings object, keeping only owned accounts" do
    other = Account.create!(family: families(:empty), name: "Not mine", accountable: OtherAsset.new, currency: "USD", balance: 0)
    Zakat::Settings.any_instance.expects(:update!).with({
      "enabled" => true, "madhhab" => "hanafi", "nisab_basis" => "gold_85g",
      "zakat_date" => "2026-06-01", "accounts" => { @gold.id.to_s => { "metal" => "gold" } } }
    )

    patch zakat_settings_url, params: { zakat_settings: {
      enabled: "1", madhhab: "hanafi", nisab_basis: "gold_85g", zakat_date: "2026-06-01",
      accounts: { @gold.id => "gold", other.id => "silver" }
    } }

    assert_redirected_to zakat_path
  end

  test "invalid settings go back to the form" do
    Zakat::Settings.any_instance.stubs(:update!).raises(ArgumentError, "bad madhhab")

    patch zakat_settings_url, params: { zakat_settings: { enabled: "1", madhhab: "nope" } }

    assert_redirected_to edit_zakat_settings_path
    assert_match "bad madhhab", flash[:alert]
  end

  private
    def stub_settings
      Zakat::Settings.any_instance.stubs(enabled?: true, madhhab: "hanafi", nisab_basis: "gold_85g",
        zakat_date: Date.new(2026, 6, 1), metal_for: "gold")
    end
end
