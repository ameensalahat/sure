class Zakat::PurificationsController < ApplicationController
  before_action :require_preview_features!
  before_action :require_non_guest!

  def create
    purification = params.require(:zakat_purification)
    account = Current.family.accounts.visible.where(owner_id: Current.user.id).find(purification[:account_id])

    Zakat::Purifications.new(user: Current.user, family: Current.family).record!(
      account: account,
      amount: BigDecimal(purification[:amount].to_s),
      date: Date.iso8601(purification[:date].to_s)
    )
    redirect_to zakat_path, notice: t(".success")
  rescue ActiveRecord::RecordNotFound, ArgumentError, Date::Error
    redirect_to zakat_path, alert: t(".invalid")
  end
end
