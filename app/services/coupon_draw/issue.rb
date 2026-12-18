module CouponDraw
  class Issue
    class Error < StandardError
      attr_reader :i18n_key
      attr_reader :http_status
      def initialize(i18n_key, http_status: :unprocessable_content)
        @i18n_key = i18n_key
        @http_status = http_status
        super(i18n_key.to_s)
      end
    end

    class MissingUserIdError       < Error; end                     # 422
    class NoCandidateError         < Error; end                     # 422
    class DuplicatePeriodError     < Error; end                     # 409
    class NoActiveTemplateError    < Error; end                     # 422
    class NotComplimentKingToday   < Error; end                     # 403
    class DisabledComplimentKingPeriodError < Error; end            # 422
    class UnavailableComplimentRewardError < Error; end
    class NotComplimentRewardRecipientError < Error; end

    # 반환: UserCoupon
    def self.call(classroom:, basis:, mode:, issued_by:, target_user_id: nil, selection_id: nil)
      now = Time.zone.now

      basis = normalize_basis(basis)
      mode  = normalize_mode(basis, mode)

      if top_mode?(basis, mode) && !classroom.compliment_king_enabled_for?(basis)
        raise DisabledComplimentKingPeriodError.new("coupons.draw.compliment_king_disabled")
      end

      if reward_mode?(mode)
        selection = reward_selection!(classroom: classroom, basis: basis, mode: mode, selection_id: selection_id, now: now)
      end

      # 1) 대상(버튼 UX: user_id 필수) + 교실 소속 보장
      raise MissingUserIdError.new("coupons.draw.user_id_required") if target_user_id.blank?

      user = classroom.students.find(target_user_id)

      if selection && !selection.includes_student?(user.id)
        raise NotComplimentRewardRecipientError.new("coupons.draw.not_reward_recipient", http_status: :forbidden)
      end

      # 2) 정책 검증: 각 기간 top 모드는 해당 기간 칭찬왕(동률 포함)이어야 함
      if top_mode?(basis, mode)
        result = ComplimentKings::Pick.call(classroom: classroom, period: basis, now: now)
        raise NoCandidateError.new("coupons.draw.no_candidate") if result.compliment_count.zero?
        raise NotComplimentKingToday.new("coupons.draw.not_today_king", http_status: :forbidden) unless result.winners.any? { |winner| winner.id == user.id }
      end

      # 3) 기간 시작 계산 & 중복 가드(daily/weekly/monthly period별 1회)
      period_start = selection&.period_start_on || UserCoupon.period_start_for(basis, now: now)
      if period_basis?(basis)
        if UserCoupon.period_duplicate_of(
             user_id:         user.id,
             classroom_id:    classroom.id,
             basis:           basis,
             basis_tag:       mode,
             period_start_on: period_start
           ).exists?
          raise DuplicatePeriodError.new(duplicate_error_key_for(basis), http_status: :conflict)

        end
      end

      # 4) 템플릿 가중 랜덤 (P2.5 개인 스코프)
      # -> 교사(issued_by) 소유 + 활성 템플릿만 후보로 사용
      personal_scope = CouponTemplate.where(created_by_id: issued_by.id, bucket: "personal", active: true)
      template = weighted_pick_from_scope(personal_scope)
      raise NoActiveTemplateError.new("coupons.draw.no_active_template") unless template

      # 5) 발급 + 이벤트 로그 (원자성 보장)
      UserCoupons::Issue.call!(
        user: user,
        classroom: classroom,
        template: template,
        issued_by: issued_by,
        issuance_basis: basis,
        period_start_on: period_start,
        basis_tag: mode
      )
    end

    # --- helpers ---

    def self.normalize_basis(basis)
      b = basis.to_s.strip
      case b
      when "manual", "daily", "weekly", "monthly" then b
      else "daily"
      end
    end

    def self.normalize_mode(basis, mode)
      m = mode.to_s.strip
      return m if m.present?
      basis == "manual" ? "default" : "#{basis}_top"
    end

    def self.top_mode?(basis, mode)
      %w[daily weekly monthly].include?(basis) && mode == "#{basis}_top"
    end

    def self.reward_mode?(mode)
      %w[weekly_reward monthly_reward].include?(mode.to_s.strip)
    end

    def self.reward_selection!(classroom:, basis:, mode:, selection_id:, now:)
      unless mode == "#{basis}_reward" && classroom.compliment_reward_enabled_for?(basis)
        raise UnavailableComplimentRewardError.new("coupons.draw.compliment_reward_disabled")
      end
      unless classroom.compliment_reward_selection_available_for?(basis, date: now.to_date)
        raise UnavailableComplimentRewardError.new("coupons.draw.compliment_reward_unavailable_today")
      end

      current_period_start = UserCoupon.period_start_for(basis, now: now)
      selections = classroom.compliment_reward_selections.where(period: basis, period_start_on: current_period_start)
      selection =
        if selection_id.present?
          selections.find_by(id: selection_id.to_s)
        else
          selections.first
        end
      raise UnavailableComplimentRewardError.new("coupons.draw.compliment_reward_not_selected") unless selection

      selection
    end

    def self.period_basis?(basis)
      %w[daily weekly monthly].include?(basis)
    end

    def self.duplicate_error_key_for(basis)
      case basis
      when "weekly" then "coupons.draw.already_issued_this_week"
      when "monthly" then "coupons.draw.already_issued_this_month"
      else "coupons.draw.already_issued_today"
      end
    end

    # 주어진 스코프에서 weight 기반 가중 랜덤 선택
    def self.weighted_pick_from_scope(scope)
      # 안전장치: DB 집계 1회, N+1 방지 위해 id/weight만 우선 읽고, 필요 시 1건만 다시 로드
      rows = scope.select(:id, :weight).load
      return nil if rows.empty?

      total = rows.sum(&:weight).to_i
      return nil if total <= 0

      pivot = rand(total)
      acc = 0
      picked_id = nil

      rows.each do |r|
        acc += r.weight.to_i
        if pivot < acc
          picked_id = r.id
          break
        end
      end

      # 최종 한 건만 전체 컬럼으로 로드
      scope.find_by(id: picked_id)
    end
  end
end
