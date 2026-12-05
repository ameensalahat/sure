# "Suggest type" for an Other Asset whose kind is "Other / not sure". It sends the asset's name
# and the description typed in the review form, and shows the suggestion in that form's frame.
# Nothing is saved here: the user confirms a kind through Zakat::AnswersController.
class Zakat::AssetSuggestionsController < ApplicationController
  include AiFeatureGuard

  before_action :require_preview_features!
  before_action :require_non_guest!
  before_action :require_zakat_enabled!
  requires_ai :classify_asset

  def create
    @account = other_assets.find { |account| account.id.to_s == params[:account_id].to_s } or raise ActiveRecord::RecordNotFound
    description = params.dig(:zakat_review, :answers, Zakat::Questions::DESCRIPTION_KEY, Zakat::Questions.target(@account)).to_s.strip

    if description.length > Zakat::Settings::MAX_ANSWER_LENGTH
      @error = :too_long
    else
      @suggestion = Zakat::AssetTypeSuggester.new(family: Current.family, user: Current.user)
                                             .suggest(name: @account.name, description: description)
    end
  rescue Zakat::AssetTypeSuggester::Error
    @error = :failed
  end

  private
    def require_zakat_enabled!
      redirect_to edit_zakat_settings_path unless Zakat::Settings.new(Current.user).enabled?
    end

    # Only Other Assets the user owns or holds a share of.
    def other_assets
      Zakat::Ownership.new(user: Current.user, family: Current.family).accounts.select { |account| account.accountable_type == "OtherAsset" }
    end
end
