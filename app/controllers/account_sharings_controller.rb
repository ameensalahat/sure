class AccountSharingsController < ApplicationController
  before_action :set_account

  def show
    @family_members = Current.family.users.where.not(id: @account.owner_id).where(active: true)
    @account_shares = @account.account_shares.includes(:user).index_by(&:user_id)
    @ownership = @account.ownership if Current.user.preview_features_enabled?
  end

  def update
    # Non-owners can update their own include_in_finances preference
    if !@account.owned_by?(Current.user) && params[:update_finance_inclusion].present?
      share = @account.account_shares.find_by!(user: Current.user)
      include_value = params.permit(:include_in_finances)[:include_in_finances]
      share.update!(include_in_finances: ActiveModel::Type::Boolean.new.cast(include_value))
      redirect_back_or_to account_path(@account), notice: t("account_sharings.update.finance_toggle_success")
      return
    end

    unless @account.owned_by?(Current.user)
      redirect_to account_path(@account), alert: t("account_sharings.update.not_owner")
      return
    end

    eligible_members = Current.family.users.where.not(id: @account.owner_id).where(active: true)

    AccountShare.transaction do
      sharing_members_params.each do |member_params|
        user = eligible_members.find_by(id: member_params[:user_id])
        next unless user

        share = @account.account_shares.find_by(user: user)

        if ActiveModel::Type::Boolean.new.cast(member_params[:shared])
          permission = AccountShare::PERMISSIONS.include?(member_params[:permission]) ? member_params[:permission] : (share&.permission || "read_only")
          if share
            share.update!(permission: permission)
          else
            @account.account_shares.create!(user: user, permission: permission, include_in_finances: true)
          end
        elsif share
          share.destroy!
        end
      end

      # A member who is no longer shared with holds no zakat share.
      @account.account_ownerships.where.not(user_id: @account.account_shares.select(:user_id)).delete_all
      update_ownership_percents! if Current.user.preview_features_enabled?
    end

    redirect_back_or_to accounts_path, notice: t("account_sharings.update.success")
  rescue Account::Ownership::InvalidShare => e
    redirect_back_or_to account_sharing_path(@account), alert: t("account_sharings.update.invalid_percent", error: e.message)
  end

  private

    # Zakat ownership shares (preview). Each shared member may hold a
    # percent; the owner keeps the rest. Saving here also confirms the split
    # for the zakat page. Raises InvalidShare, which rolls the whole update back.
    def update_ownership_percents!
      shared = sharing_members_params.select { |member| ActiveModel::Type::Boolean.new.cast(member[:shared]) }
      Zakat::Ownership.new(user: Current.user, family: Current.family)
        .confirm_split!(@account, shared.to_h { |member| [ member[:user_id], member[:percent] ] })
    end

    def set_account
      @account = Current.user.accessible_accounts.find(params[:account_id])
    end

    def sharing_members_params
      return [] unless params.dig(:sharing, :members)

      params.require(:sharing).permit(
        members: [ :user_id, :shared, :permission, :percent ]
      )[:members]&.values || []
    end
end
