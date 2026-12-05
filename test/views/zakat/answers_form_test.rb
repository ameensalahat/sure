require "test_helper"

class Zakat::AnswersFormTest < ActionView::TestCase
  test "renders a select with the options, the current answer and the item's name" do
    account = accounts(:property)
    question = question_for(:hold_to_sell, account, answer: "no")

    render partial: "zakat/answers/form", locals: { question: question }

    assert_includes rendered, zakat_answers_path
    assert_includes rendered, I18n.t("zakat.answers.questions.hold_to_sell.label", name: account.name)
    assert_select "select option[selected][value=no]"
    assert_select "input[type=hidden][name='zakat_answer[question_key]'][value=hold_to_sell]"
    assert_select "input[name='zakat_answer[description]']", count: 0
  end

  test "an other asset kind question has a description field, a holding question the security" do
    render partial: "zakat/answers/form", locals: { question: question_for(:other_asset_kind, accounts(:other_asset), note: "A shop") }
    assert_select "input[name='zakat_answer[description]'][value='A shop']"

    security = Security.create!(ticker: "ZF#{SecureRandom.hex(2).upcase}", name: "Zakat Fund")
    render partial: "zakat/answers/form", locals: { question: question_for(:share_intent, accounts(:investment), security: security) }
    assert_select "input[type=hidden][name='zakat_answer[security_id]'][value='#{security.id}']"
    assert_includes rendered, "Zakat Fund"
  end

  private
    def question_for(key, account, answer: nil, security: nil, note: nil)
      Zakat::Question.new(
        key: key, account: account, security: security, answer: answer, note: note,
        options: Zakat::Questions::OPTIONS.fetch(key).map { |value| { value: value, label_key: "zakat.answers.questions.#{key}.options.#{value}" } }
      )
    end
end
