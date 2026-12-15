require "rails_helper"

RSpec.describe "Coupon draw", type: :system do
  include ActionView::RecordIdentifier
  include Warden::Test::Helpers

  let(:classroom) { create(:classroom) }
  let(:teacher) { create(:user, :teacher) }
  let(:student) { create(:user, :student) }
  let(:coupon_template) { create(:coupon_template, created_by: teacher) }
  let(:draw_label) { I18n.t("ui.buttons.draw_random_coupon") }
  let(:overlay) { "#coupon_animation_overlay" }
  let(:coupon_list) { "##{dom_id(student, :coupons)}" }

  before do
    driven_by :selenium, using: :headless_chrome
    create(:classroom_membership, classroom: classroom, user: teacher, role: "teacher")
    create(:classroom_membership, classroom: classroom, user: student, role: "student")
    coupon_template
    login_as teacher, scope: :user

    visit classroom_student_path(classroom, student, open_coupon_assignment: "1")
  end

  after { Warden.test_reset! }

  it "shows the coupon after the animation and updates the list after closing" do
    click_button draw_label

    expect(page).to have_css(overlay, text: coupon_template.title)
    expect(page).to have_no_css(coupon_list, text: coupon_template.title)

    find(overlay).click

    expect(page).to have_no_css(overlay)
    expect(page).to have_css(coupon_list, text: coupon_template.title)
  end

  it "skips the animation on the first overlay click and issues one coupon across rapid clicks" do
    click_state = page.evaluate_async_script(<<~JS, find_button(draw_label), overlay)
      const [button, overlaySelector, done] = arguments
      let submissions = 0
      button.form.addEventListener("submit", () => { submissions += 1 })

      // Click as soon as the overlay opens, before the animation timers can run.
      const observer = new MutationObserver(() => {
        const overlay = document.querySelector(overlaySelector)
        if (!overlay) return

        observer.disconnect()
        overlay.click()
        done({ submissions, overlayBeforeResponse, result: overlay.isConnected ? overlay.innerText : null })
      })
      observer.observe(document.body, { childList: true })

      button.click()
      button.click()
      const overlayBeforeResponse = Boolean(document.querySelector(overlaySelector))
    JS

    expect(click_state).to include("submissions" => 1, "overlayBeforeResponse" => false)
    expect(click_state.fetch("result")).to include(coupon_template.title)
    expect(page).to have_css(overlay, text: coupon_template.title)
    expect(page).to have_no_css(coupon_list, text: coupon_template.title)

    page.execute_script(<<~JS, find(overlay))
      const overlay = arguments[0]
      overlay.click()
      overlay.click()
    JS

    expect(page).to have_no_css(overlay)
    expect(page).to have_css(coupon_list, text: coupon_template.title)
    expect(UserCoupon.where(user: student, classroom: classroom)).to contain_exactly(
      have_attributes(coupon_template: coupon_template)
    )
  end
end
