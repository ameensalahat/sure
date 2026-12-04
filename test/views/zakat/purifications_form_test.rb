require "test_helper"

class Zakat::PurificationsFormTest < ActionView::TestCase
  test "renders a plain form posting to the purification route" do
    account = accounts(:depository)

    render partial: "zakat/purifications/form", locals: { accounts: [ account ], account: account, amount: 300 }

    assert_includes rendered, zakat_purifications_path
    assert_includes rendered, account.name
    assert_includes rendered, 'value="300"'
    assert_includes rendered, I18n.t("zakat.purifications.form.submit")
  end
end
