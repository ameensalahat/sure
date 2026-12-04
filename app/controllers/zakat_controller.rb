# Plain page for checking every number behind the zakat result. The real
# interface is built separately on top of Zakat::Result.
class ZakatController < ApplicationController
  before_action :require_preview_features!

  def show
    @result = Zakat::Calculator.new(user: Current.user, family: Current.family).result
    return redirect_to(edit_zakat_settings_path) if @result.status == :disabled

    @currency = Current.family.primary_currency_code
    @payment_accounts = Current.family.accounts.visible.where(owner_id: Current.user.id).order(:name)
  end
end
