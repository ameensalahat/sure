require "test_helper"

class Zakat::AnswersFormTest < ActionView::TestCase
  test "the review form shows every question in one form, prefilled with the answer or the suggestion" do
    house = accounts(:property)
    box = accounts(:other_asset)
    questions = [
      question_for(:other_asset_kind, box, answer: "other", note: "A painting"),
      question_for(:hold_to_sell, house, suggested: "no")
    ]

    render partial: "zakat/answers/review_form", locals: { questions: questions }

    assert_select "form[action='#{zakat_answers_path}']", count: 1
    assert_select "select[name='zakat_review[answers][other_asset_kind][#{box.id}]'] option[selected][value='other']"
    assert_select "input[name='zakat_review[answers][other_asset_other][#{box.id}]'][value='A painting']"
    assert_select "select[name='zakat_review[answers][hold_to_sell][#{house.id}]'] option[selected][value='no']"
    assert_includes rendered, I18n.t("zakat.answers.questions.hold_to_sell.label", name: house.name)
    assert_select "button[type=submit]", text: I18n.t("zakat.answers.review_form.submit"), count: 1
  end

  test "a saved answer wins over the suggestion; a holding question names the security" do
    house = accounts(:property)
    brokerage = accounts(:investment)
    security = securities(:aapl)

    render partial: "zakat/answers/review_form", locals: { questions: [
      question_for(:hold_to_sell, house, answer: "yes", suggested: "no"),
      question_for(:share_intent, brokerage, security: security)
    ] }

    assert_select "select[name='zakat_review[answers][hold_to_sell][#{house.id}]'] option[selected][value='yes']"
    assert_select "select[name='zakat_review[answers][share_intent][#{brokerage.id}:#{security.id}]']"
    assert_includes rendered, security.name
  end

  test "a description question is a text field" do
    box = accounts(:other_asset)

    render partial: "zakat/answers/review_form", locals: { questions: [ question_for(:other_asset_other, box, answer: "A painting") ] }

    assert_select "input[type=text][name='zakat_review[answers][other_asset_other][#{box.id}]'][value='A painting']"
  end

  test "the single-question form posts the same shape" do
    house = accounts(:property)

    render partial: "zakat/answers/form", locals: { question: question_for(:hold_to_sell, house, answer: "no") }

    assert_select "select[name='zakat_review[answers][hold_to_sell][#{house.id}]'] option[selected][value='no']"
  end

  private
    def question_for(key, account, answer: nil, security: nil, note: nil, suggested: nil)
      Zakat::Question.new(
        key: key, account: account, security: security, answer: answer, note: note, suggested: suggested,
        options: Zakat::Questions::OPTIONS.fetch(key, []).map { |value| { value: value, label_key: "zakat.answers.questions.#{key}.options.#{value}" } }
      )
    end
end
