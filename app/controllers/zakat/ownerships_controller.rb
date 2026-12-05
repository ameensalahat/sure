# The owner of a shared account sets who owns how much of it for zakat, or
# keeps it all with one click. Same rules as the sharing page.
class Zakat::OwnershipsController < ApplicationController
  before_action :require_preview_features!
  before_action :require_non_guest!
  before_action :require_zakat_enabled!

  def update
    account = Current.family.accounts.historical.find(params[:id])
    return redirect_to(zakat_path, alert: t(".not_owner")) unless account.owned_by?(Current.user)

    Zakat::Ownership.new(user: Current.user, family: Current.family).confirm_split!(account, member_percents)
    redirect_to zakat_path, notice: t(".success")
  rescue ActiveRecord::RecordNotFound
    redirect_to zakat_path, alert: t(".not_found")
  rescue Account::Ownership::InvalidShare => e
    redirect_to zakat_path, alert: t(".invalid", error: e.message)
  end

  private
    def require_zakat_enabled!
      redirect_to edit_zakat_settings_path unless Zakat::Settings.new(Current.user).enabled?
    end

    # "All mine" keeps 100% for the owner; otherwise { user_id => percent }.
    def member_percents
      return {} if params[:all_mine].present?

      params.fetch(:zakat_ownership, {}).permit(members: {})[:members].to_h
    end
end
