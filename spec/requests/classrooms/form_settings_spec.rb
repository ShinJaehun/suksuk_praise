require "rails_helper"

RSpec.describe "Classroom form settings", type: :request do
  let(:admin) { create(:user, :admin, name: "관리자") }
  let(:teacher) { create(:user, :teacher) }
  let(:school) { create(:school) }
  let(:manager) { create(:user, :teacher) }

  describe "GET /classrooms/new" do
    it "shows the shared classroom settings form" do
      sign_in admin

      get new_classroom_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("교실 기본 정보")
      expect(response.body).to include("칭찬왕 설정")
      expect(response.body).to include("메시지 관리")
      expect(response.body).to include("message_policy")
      expect(response.body).to include("교실 이름은 50자 이내로 입력해 주세요.")
      expect(response.body).to include('name="classroom[school_id]"')
      expect(response.body).not_to include('data-compliment-feedback-target="soundToggle"')
    end

    it "shows structure settings without teacher assignment or operation settings to a manager" do
      create(:school_membership, :manager, school: school, user: manager)
      sign_in manager

      get new_classroom_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("교실 기본 정보")
      expect(response.body).to include('name="classroom[name]"', 'name="classroom[grade]"')
      expect(response.body).not_to include('name="classroom[school_id]"')
      expect(response.body).not_to include('name="classroom[teacher_ids][]"')
      expect(response.body).not_to include("칭찬왕 설정")
      expect(response.body).not_to include("메시지 관리")
      expect(response.body).not_to include("message_policy")
    end

    it "does not show teacher assignment guidance, links, or inputs to an admin" do
      sign_in admin

      get new_classroom_path

      expect(response).to have_http_status(:ok)
      form = Nokogiri::HTML(response.body).at_css(%(form[action="#{classrooms_path}"]))
      expect(form.text).not_to include("담당 선생님", "선생님 관리로 이동")
      expect(form.at_css(%(a[href*="/teachers"]))).to be_nil
      expect(form.at_css('input[name="classroom[teacher_ids][]"]')).to be_nil
    end
  end

  describe "POST /classrooms" do
    it "creates an admin classroom with settings and no teacher assignment" do
      sign_in admin

      post classrooms_path, params: {
        classroom: {
          name: "새 설정 교실",
          school_id: school.id,
          grade: 4,
          daily_compliment_king_enabled: "0",
          weekly_compliment_king_enabled: "1",
          monthly_compliment_king_enabled: "1",
          message_policy: "student_initiated"
        }
      }

      classroom = Classroom.find_by!(name: "새 설정 교실")
      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.daily_compliment_king_enabled?).to eq(false)
      expect(classroom.weekly_compliment_king_enabled?).to eq(true)
      expect(classroom.monthly_compliment_king_enabled?).to eq(true)
      expect(classroom).to have_attributes(weekly_compliment_reward_enabled: false, monthly_compliment_reward_enabled: false)
      expect(classroom.message_policy).to eq("student_initiated")
      expect(classroom.classroom_memberships.teacher).to be_empty
    end

    it "rejects a classroom name with more than 50 characters" do
      create(:school_membership, :manager, school: school, user: manager)
      sign_in manager

      expect do
        post classrooms_path, params: {
          classroom: {
            name: "가" * 51
          }
        }
      end.not_to change(Classroom, :count)

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.body).to include("50")
    end

    it "ignores teacher assignment params on admin classroom creation" do
      sign_in admin

      expect do
        post classrooms_path, params: {
          classroom: {
            name: "담당 교사 없는 교실",
            school_id: school.id,
            grade: 4,
            teacher_ids: [ teacher.id.to_s ]
          }
        }
      end.to change(Classroom, :count).by(1)

      classroom = Classroom.find_by!(name: "담당 교사 없는 교실")
      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.classroom_memberships.teacher).to be_empty
    end

    it "creates an admin classroom without a selected teacher membership" do
      sign_in admin

      post classrooms_path, params: {
        classroom: {
          name: "관리자 생성 교실",
          school_id: school.id,
          grade: 4
        }
      }

      classroom = Classroom.find_by!(name: "관리자 생성 교실")
      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.classroom_memberships.teacher.exists?(user: teacher)).to eq(false)
      expect(classroom.classroom_memberships.teacher.exists?(user: admin)).to eq(false)
    end
  end

  describe "GET /classrooms/:id/edit" do
    it "redirects a guest to sign in" do
      classroom = create(:classroom, school: school)

      get edit_classroom_path(classroom)

      expect(response).to redirect_to(new_user_session_path)
    end

    it "shows only structure fields to an unassigned manager" do
      create(:school_membership, :manager, school: school, user: manager)
      classroom = create(:classroom, school: school)
      sign_in manager

      get edit_classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("교실 기본 정보")
      expect(response.body).to include('name="classroom[name]"', 'name="classroom[grade]"')
      expect(response.body).not_to include('name="classroom[school_id]"')
      expect(response.body).not_to include('name="classroom[teacher_ids][]"')
      expect(response.body).not_to include("칭찬왕 설정")
      expect(response.body).not_to include("메시지 관리")
      expect(response.body).not_to include("message_policy")
      expect(response.body).not_to include('data-compliment-feedback-target="soundToggle"')
    end

    it "shows operation settings to a manager assigned as the classroom teacher" do
      create(:school_membership, :manager, school: school, user: manager)
      classroom = create(:classroom, school: school)
      create(:classroom_membership, classroom: classroom, user: manager, role: :teacher)
      sign_in manager

      get edit_classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("교실 기본 정보")
      expect(response.body).to include('name="classroom[name]"', 'name="classroom[grade]"')
      expect(response.body).not_to include('name="classroom[school_id]"')
      expect(response.body).not_to include('name="classroom[teacher_ids][]"')
      expect(response.body).to include("칭찬왕 설정")
      expect(response.body).to include("메시지 관리")
      expect(response.body).to include("message_policy")
      expect(response.body).to include('data-compliment-feedback-target="soundToggle"')
    end

    it "shows only operation settings to an assigned regular teacher" do
      classroom = create(:classroom, school: school)
      create(:classroom_membership, classroom: classroom, user: teacher, role: :teacher)
      sign_in teacher

      get edit_classroom_path(classroom)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include('name="classroom[name]"')
      expect(response.body).not_to include('name="classroom[school_id]"')
      expect(response.body).not_to include('name="classroom[grade]"')
      expect(response.body).not_to include('name="classroom[teacher_ids][]"')
      expect(response.body).to include('name="classroom[daily_compliment_king_enabled]"')
      expect(response.body).to include('name="classroom[message_policy]"')
      document = Nokogiri::HTML(response.body)
      sound_toggle = document.at_css('button[data-compliment-feedback-target="soundToggle"]')
      expect(sound_toggle).to be_present
      expect(sound_toggle["type"]).to eq("button")
      expect(sound_toggle["role"]).to eq("switch")
      expect(sound_toggle["aria-checked"]).to eq("true")
      expect(sound_toggle["aria-label"]).to eq(I18n.t("classrooms.show.compliment_sound"))
      expect(sound_toggle.ancestors("form")).to be_empty
      expect(document.at_css('audio[data-compliment-feedback-target="audio"]')).to be_nil
    end

    it "shows structure and operation settings to an admin" do
      classroom = create(:classroom, school: school)
      sign_in admin

      get edit_classroom_path(classroom)

      expect(response.body).to include(
        'name="classroom[name]"',
        'name="classroom[grade]"',
        'name="classroom[daily_compliment_king_enabled]"',
        'name="classroom[message_policy]"'
      )
      expect(response.body).not_to include('name="classroom[school_id]"')
      expect(response.body).to include(school.name)
      expect(response.body).to include('data-compliment-feedback-target="soundToggle"')
    end
  end

  describe "PUT /classrooms/:id" do
    it "updates classroom settings through the existing REST path" do
      classroom = create(:classroom, school: school, name: "기존 교실")
      sign_in admin

      put classroom_path(classroom), params: {
        classroom: {
          name: "변경 교실",
          school_id: school.id,
          grade: classroom.grade,
          daily_compliment_king_enabled: classroom.daily_compliment_king_enabled ? "1" : "0",
          weekly_compliment_king_enabled: classroom.weekly_compliment_king_enabled ? "1" : "0",
          monthly_compliment_king_enabled: classroom.monthly_compliment_king_enabled ? "1" : "0",
          message_policy: classroom.message_policy
        }
      }

      expect(response).to redirect_to(classroom_path(classroom))
      expect(classroom.reload.name).to eq("변경 교실")
    end
  end
end
