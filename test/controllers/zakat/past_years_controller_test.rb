require "test_helper"

class Zakat::PastYearsControllerTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @user.update!(preferences: { "preview_features_enabled" => true,
                                 "religion" => "islam", "zakat" => { "enabled" => true, "madhhab" => "hanafi", "nisab_basis" => "gold_85g", "zakat_date" => Date.current.iso8601 } })
  end

  test "asks how many years, then lists each year" do
    get zakat_past_years_url
    assert_response :success
    assert_select "input[name=years]"
    assert_select "table", count: 0

    year = Zakat::PastYears::Year.new(start_date: Date.new(2024, 1, 1), zakat_date: Date.new(2024, 12, 20),
      result: Zakat::Result.new(status: :due, zakat_due: Money.new(500, "USD"), remaining: Money.new(500, "USD")))
    Zakat::PastYears.any_instance.stubs(:years).returns([ year ])
    Zakat::PastYears.any_instance.stubs(:total_remaining).returns(Money.new(500, "USD"))

    get zakat_past_years_url(years: 3)
    assert_response :success
    assert_select "table tbody tr", count: 1
    assert_includes response.body, "2024-12-20"
  end

  test "requires preview features and zakat" do
    @user.update!(preferences: { "religion" => "islam", "zakat" => { "enabled" => true } })
    get zakat_past_years_url
    assert_response :redirect

    @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam" })
    get zakat_past_years_url
    assert_redirected_to edit_zakat_settings_url
  end
end
