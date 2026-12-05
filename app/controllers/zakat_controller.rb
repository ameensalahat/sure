# Plain page for checking every number behind the zakat result. The real
# interface is built separately on top of Zakat::Result.
class ZakatController < ApplicationController
  before_action :require_preview_features!

  def show
    @result = Zakat::Calculator.new(user: Current.user, family: Current.family).result
    return redirect_to(edit_zakat_settings_path) if @result.status == :disabled

    # The review comes first on every visit; the rest of the page once it is
    # confirmed (remembered in the session only).
    @review_questions = Zakat::Questions.new(user: Current.user, family: Current.family,
      accounts: Zakat::Ownership.new(user: Current.user, family: Current.family).accounts).review
    return render(:review) if @review_questions.any? && !session[:zakat_reviewed]

    @currency = Current.family.primary_currency_code
    # Until the shares are set there is no zakat to show, only the lines.
    @figures_hidden = %i[needs_ownership waiting_for_owner].include?(@result.status)
    @payment_accounts = Current.family.accounts.visible.where(owner_id: Current.user.id).order(:name)
    # Interest is given away from the account it is in, by that account's owner.
    @purify_rows = @result.lines.select do |row|
      row.line.treatment == :purify && row.line.amount && @payment_accounts.include?(row.line.account)
    end
  end
end
