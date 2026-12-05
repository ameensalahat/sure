require "test_helper"

# The Other Asset "Type" dropdown exists only for zakat users (preview on,
# zakat enabled); everyone else sees and posts the form as before.
class OtherAssetSubtypesTest < ActionDispatch::IntegrationTest
  setup do
    sign_in @user = users(:family_admin)
    @account = accounts(:other_asset)
  end

  test "the new and edit forms show the type only to a preview user with zakat enabled" do
    [ {}, { "preview_features_enabled" => true }, { "religion" => "islam", "zakat" => { "enabled" => true } } ].each do |prefs|
      @user.update!(preferences: prefs)
      get new_other_asset_url
      assert_select "select[name='account[subtype]']", count: 0
      get edit_account_url(@account)
      assert_select "select[name='account[subtype]']", count: 0
    end

    enable_zakat
    get new_other_asset_url
    assert_select "select[name='account[subtype]'] option", count: OtherAsset::SUBTYPES.size + 1
    get edit_account_url(@account)
    assert_select "select[name='account[subtype]'] option[value='work_equipment']", text: "Equipment used for work"
  end

  test "saving the form stores each of the nine types" do
    enable_zakat

    OtherAsset::SUBTYPES.each_key do |subtype|
      patch other_asset_url(@account), params: { account: { name: @account.name, subtype: subtype } }
      assert_equal subtype, @account.reload.subtype
    end
  end

  test "an unknown legacy type still saves" do
    @account.accountable.update!(subtype: "imported_thing")

    patch other_asset_url(@account), params: { account: { name: "Renamed" } }

    assert_equal [ "Renamed", "imported_thing" ], [ @account.reload.name, @account.subtype ]
  end

  test "a set type shows its label; no type shows the account type as before" do
    @account.accountable.update!(subtype: "receivable")
    assert_equal [ "Money Owed", "Money owed to me" ], [ @account.reload.short_subtype_label, @account.long_subtype_label ]

    @account.accountable.update!(subtype: nil)
    assert_equal OtherAsset.display_name, @account.reload.short_subtype_label
  end

  private
    def enable_zakat
      @user.update!(preferences: { "preview_features_enabled" => true, "religion" => "islam", "zakat" => { "enabled" => true } })
    end
end
