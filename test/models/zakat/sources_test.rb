require "test_helper"

class Zakat::SourcesTest < ActiveSupport::TestCase
  test "finds every source an evidence text names, in the order it names them" do
    sources = Zakat::Sources.cited_in("IIFA 62 (11/6); IIFA 10 (10/2): the capital is zakatable")

    assert_equal %i[iifa_62 iifa_10], sources.map(&:key)
    assert_equal "https://iifa-aifi.org/en/32234.html", sources.last.url
  end

  test "a citation followed by a digit is another source" do
    assert_equal %i[iifa_10], Zakat::Sources.cited_in("IIFA 10 (10/2)").map(&:key)
    assert_equal %i[iifa_1 islamonline_debts], Zakat::Sources.cited_in("IIFA 1 (1/2); IslamOnline (zakat on debts)").map(&:key)
    assert_empty Zakat::Sources.cited_in("Items not calculated: hsa")
    assert_empty Zakat::Sources.cited_in(nil)
  end

  test "a source without a link is kept as text" do
    source = Zakat::Sources.cited_in("Dar al-Ifta 456; IslamQA 125918: no zakat on equipment used for work").first

    assert_equal :dar_alifta_456, source.key
    assert_nil source.url
  end

  test "every source the Hanafi rules and the harvest rule cite has an entry" do
    text = Rails.root.join("app/models/zakat/madhhab/hanafi/account_rules.rb").read +
      Rails.root.join("app/models/zakat/madhhab/hanafi.rb").read
    citations = text.scan(/(?:IIFA|IslamQA|Bukhari|Dar al-Ifta(?: Egypt)?|AAOIFI Standard|Ibn Baz) \d+/).uniq

    assert_not_empty citations
    citations.each do |citation|
      assert_not_empty Zakat::Sources.cited_in(citation), citation
    end
  end

  test "every step names known sources" do
    %i[rate nisab hawl hawl_drop debts add_back interest].each do |step|
      assert_kind_of Array, Zakat::Sources.for_step(step)
    end
    assert_equal %i[dar_alifta_15928], Zakat::Sources.for_step(:debts).map(&:key)
  end
end
