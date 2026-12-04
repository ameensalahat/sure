class Zakat::PaymentsController < ApplicationController
  before_action :require_preview_features!
  before_action :require_non_guest!

  def create
    payment = params.require(:zakat_payment)
    account = Current.family.accounts.visible.where(owner_id: Current.user.id).find(payment[:account_id])
    amount = BigDecimal(payment[:amount].to_s)
    raise ArgumentError, "amount must be positive" unless amount.positive?

    Zakat::Payments.new(user: Current.user, family: Current.family).record!(
      account: account,
      amount: Money.new(amount, account.currency),
      date: Date.iso8601(payment[:date].to_s)
    )
    redirect_to zakat_path, notice: t(".success")
  rescue ActiveRecord::RecordNotFound, ArgumentError, Date::Error
    redirect_to zakat_path, alert: t(".invalid")
  end
end
