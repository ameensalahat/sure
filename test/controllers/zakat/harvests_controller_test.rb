require "test_helper"

class Zakat::HarvestsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam" })
  end

  test "shows the empty calculator" do
    get zakat_harvest_url

    assert_response :success
    assert_select "input[name='harvest[harvest_kg]']"
    assert_select "select[name='harvest[irrigation]'] option[value=natural]"
    assert_not_includes response.body, I18n.t("zakat.harvests.show.due")
  end

  test "calculates the user's share at the rate for how the land was watered" do
    get zakat_harvest_url, params: { harvest: { harvest_kg: "2000", ownership_percent: "25", irrigation: "costly" } }

    assert_response :success
    assert_includes response.body, I18n.t("zakat.harvests.show.kg", amount: "500")
    assert_includes response.body, I18n.t("zakat.harvests.show.kg", amount: "25")
    assert_includes response.body, I18n.t("zakat.harvests.show.rates.costly")
    assert_select "input[name='harvest[harvest_kg]'][value='2000']"
  end

  test "invalid figures show what is wrong and no result" do
    get zakat_harvest_url, params: { harvest: { harvest_kg: "-1", ownership_percent: "25", irrigation: "natural" } }

    assert_response :success
    assert_not_includes response.body, I18n.t("zakat.harvests.show.due")
  end

  test "nothing is saved" do
    assert_no_changes -> { @user.reload.preferences } do
      get zakat_harvest_url, params: { harvest: { harvest_kg: "100", ownership_percent: "100", irrigation: "natural" } }
    end
  end

  test "is only for preview users whose religion is Islam" do
    @user.update!(preferences: { "preview_features_enabled" => true })
    get zakat_harvest_url
    assert_redirected_to settings_preferences_path
  end

  test "the zakat page links to the calculator" do
    @user.update!(preferences: @user.preferences.merge("zakat" => { "enabled" => true }))
    Zakat::Calculator.any_instance.stubs(:result).returns(Zakat::Result.new(status: :not_due, lines: []))

    get zakat_url

    assert_select "a[href=?]", zakat_harvest_path
  end
end
