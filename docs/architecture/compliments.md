# Compliments Architecture

이 문서는 **쑥쑥칭찬통장(SukSuk Praise)** 앱의 칭찬(Compliment) 기능 구조를 개발자 관점에서 정리한 문서다.

---

## 1. 주요 개념

### Compliment

```rb
class Compliment < ApplicationRecord
  belongs_to :giver, class_name: "User"
  belongs_to :receiver, class_name: "User"
  belongs_to :classroom

  validates :classroom, :given_at, presence: true
end
```

칭찬은 교사가 특정 교실의 학생에게 부여하는 이벤트이며,
학생의 점수(points) 누적과 연결된다.

맞춤 칭찬은 별도의 행동 기록이 아니라 `reason` snapshot이 붙은 일반 `Compliment`다.
일반 칭찬은 `compliment_preset_id`와 `reason`이 비어 있을 수 있고, 맞춤 칭찬은 선택한
사용자 소유 `ComplimentPreset` 참조와 생성 당시 preset 문구를 `reason`에 복사해 저장한다.

---

## 2. 관련 역할

### teacher
- 자신의 교실 학생에게 칭찬 생성 가능
- 담당 교실의 inactive 학생이 받은 과거 칭찬은 조회 가능

### admin
- 전체 조회/관리 가능(정책에 따라)
- 활성 학교의 현재 학급에서 학생이 오늘 받은 가장 최근 칭찬 1개를 취소할 수 있다.

### student
- 직접 칭찬 생성 불가
- active student membership이 있는 교실에서 본인이 받은 칭찬만 접근 가능

---

## 3. 데이터 흐름

기본 흐름은 다음과 같다.

1. 교사가 `ComplimentsController#create` 호출
2. `authorize @classroom, :create_compliment?`
3. 중복 요청 방지 로직 적용
4. 트랜잭션으로 `Compliment` 생성
5. `receiver.increment!(:points)` 로 학생 점수 증가

### 당일 칭찬 지급 취소

- global admin만 학생 개인 화면의 공통 프로필 카드에서 `칭찬 취소` 버튼을 사용할 수 있다. 교실 학생 카드에는 취소 버튼을 표시하지 않는다. 학생에게 현재 학급의 active student membership이 필요하며 오늘 받은 칭찬이 없으면 버튼을 비활성화한다.
- `DELETE /classrooms/:classroom_id/students/:student_id/compliments/:id`는 `ClassroomPolicy#cancel_compliment?`로 권한을 확인한다. URL 학급과 학생을 기준으로 Rails `Time.zone.today.all_day`의 칭찬을 `given_at DESC, id DESC` 순서로 조회한다. 최신 record ID가 요청 ID와 일치하는 경우에만 삭제할 수 있다. 이전 날짜, 다른 학생·학급, 이미 취소됐거나 최근 칭찬이 변경된 요청은 거부한다.
- `Compliment.cancel_latest_today!`는 기존 지급과 같은 classroom row를 잠그고 active membership과 학생을 잠근 뒤 대상과 points를 재검증한다. PostgreSQL의 `FOR NO KEY UPDATE`를 사용하여 지급 잠금과 직렬화하면서 쿠폰 이벤트의 classroom 외래 키 확인을 허용한다. points가 0 이하이거나 `nil`이면 취소를 거부한다. `destroy!`와 `receiver.decrement!(:points)`를 하나의 트랜잭션에서 수행하며 연결된 활동 메모도 기존 `dependent: :destroy`에 따라 함께 삭제한다. 실패하면 전체 변경을 롤백한다.
- 칭찬 활동 메모 생성은 같은 classroom lock 안에서 원본 칭찬을 다시 조회한 후 저장한다. 취소와 동시에 이전 원본에 연결된 메모가 새로 생성되는 상황을 방지한다.
- 기존 지급 Turbo 응답은 개인 화면의 취소 버튼도 갱신한다. 취소 요청의 HTML 및 Turbo 응답은 동일 학생의 개인 페이지로 303 redirect하여 KPI, 활동 기록, 기간별 집계를 다시 조회한다. 허용된 현재 학생의 페이지 경로만 반환하며, 그 외에는 해당 학생의 기본 상세 페이지로 이동한다.
- 이미 발급된 쿠폰이나 쿠폰 이벤트는 유지한다. 기존 지급 중복 방지 규칙을 유지하며, 취소한 record는 별도의 이력으로 저장하지 않는다. 취소 후 칭찬왕 집계는 기존 조회 규칙에 따라 계산한다.

### 교실 학생 카드 피드백

트랜잭션이 성공하면 Turbo 응답은 학생 카드의 칭찬 수 갱신에 칭찬 ID가 포함된 일회용 신호를 삽입한다. 교실의 `compliment-feedback` Stimulus 컨트롤러가 신호를 제거한 뒤 숫자 확대와 `+1`을 표시한다. 이미 처리한 칭찬 ID는 다시 실행하지 않으며, 신호와 `+1`은 Turbo 캐시에서 제외한다. 중복 거부와 트랜잭션 롤백 응답은 신호 없이 기존 부분 갱신을 유지한다.

효과음은 Sprockets manifest에 등록한 `retro_coin.wav`를 `asset_path`로 제공하고, 교실 화면의 오디오 요소 하나에서 재생한다. 교실 설정 화면에서 ON/OFF를 변경하면 브라우저의 `localStorage` 키 `suksuk-praise:compliment-sound`에 `on` 또는 `off`를 즉시 저장한다. 기본값은 ON이며 교실 화면과 설정 화면의 Stimulus 연결 시 저장된 설정을 다시 읽는다. 재생 중에는 추가 재생을 건너뛰며, 브라우저가 재생을 차단해도 칭찬 수 갱신과 시각적 피드백은 계속 진행한다.

---

## 4. 핵심 규칙

- 칭찬은 교실(context)을 가진다.
- giver / receiver / classroom 관계가 일관되어야 한다.
- 권한 없는 사용자는 칭찬 생성 불가
- 새 칭찬 대상은 active 학생으로 제한하며, inactive 학생의 과거 칭찬 기록은 보존한다.
- 동일 요청의 짧은 시간 내 중복 생성은 방지
- 칭찬 생성과 points 증가는 함께 처리되어야 한다.
- 맞춤 칭찬도 같은 생성 transaction 안에서 `Compliment` 생성과 points 증가를 처리한다.
- 맞춤 칭찬 preset은 teacher/admin 사용자 개인 소유이며 사용자별 active 5개까지 허용한다.
- 같은 사용자는 담당하는 모든 교실에서 같은 preset을 사용하고, 같은 교실의 다른 교사는 각자 자신의 preset만 사용한다.
- preset을 수정하거나 비활성화해도 과거 칭찬 로그는 `Compliment#reason` snapshot을 표시한다.
- 맞춤 칭찬도 총 칭찬 수, 일간·주간·월간 칭찬왕, 쿠폰 발급/추첨 정책에 일반 칭찬과 동일하게 포함된다.
- `/compliment_events` 전역 칭찬 로그는 접근 가능한 교실의 일반 칭찬과 맞춤 칭찬을 같은 목록에서 최신순으로 보여준다.
- 칭찬 로그의 맞춤 칭찬 구분은 `compliment_preset_id`가 아니라 `reason` snapshot 존재 여부를 기준으로 한다.
- 칭찬 로그는 일반 단일 교실 teacher에게 유일한 담당 교실을 자동 적용하고, admin·복수 교실 teacher·school manager는 교실 선택 UI를 사용한다.
- school manager는 manager 권한만으로 학교 전체 칭찬 로그를 볼 수 없고, teacher membership이 있는 교실만 기존 teacher 범위로 조회한다.
- 칭찬 로그는 교실 필터, 교실 선택 또는 자동 선택 후 사용할 수 있는 학생 필터, 기간 필터, 일반/맞춤 칭찬 종류 필터, 칭찬 시각 정렬, pagination을 제공한다.
- 칭찬 로그의 기본 기간은 최근 7일이며 기간 계산은 `Compliment#given_at`을 기준으로 한다.
- 칭찬 로그 정렬은 기본 최신순 `given_at DESC, id DESC`이고 오래된순은 `given_at ASC, id ASC`으로 tie-breaker를 유지한다.
- pagination은 유효한 filter parameter를 `/compliment_events` 경로에서 보존한다.
- `/compliment_templates` 전역 관리 화면은 로그인한 teacher/admin 자신의 자주 쓰는 칭찬 preset만 관리하며 교실 필터는 없다. 내부 모델과 테이블은 `ComplimentPreset`, `compliment_presets`를 유지한다.
- 칭찬 로그와 자주 쓰는 칭찬 관리는 현재 교실 문맥 없이 navbar 전역 링크로 접근하고, 교실 show 화면은 학생 칭찬 운영에 집중한다.
- 실제 `Compliment`는 계속 칭찬이 발생한 `classroom_id`에 소속된다.

---

## 5. 안전장치

- `DUP_WINDOW` 기반 중복 요청 방지
- 트랜잭션으로 칭찬 생성 + points 증가를 묶음 처리
- teacher/admin 권한 정책으로 접근 제어

---

## 6. 칭찬왕 집계

- 일간·주간·월간 집계는 `ComplimentKings::Pick`이 담당한다.
- 일간은 해당 날짜, 주간은 월요일 시작 주, 월간은 달력 월을 Rails `Time.zone` 기준으로 계산한다.
- 활성 학생만 집계하며, 최고 횟수가 같은 학생은 모두 결과에 포함한다.
- 결과를 별도 선정 record로 저장하지 않고 조회할 때마다 다시 계산한다.
- 교실별 기간 활성 설정은 화면과 서버측 쿠폰 발급에 모두 적용한다.

상세 정책과 향후 학교 운영일 연동 계획은
[`weekly_monthly_compliment_king.md`](../specs/weekly_monthly_compliment_king.md)를 참고한다.

- 주간·월간 칭찬 보상은 현재 재적 학생 전체의 평균 이상 학생을 `ComplimentRewards::Select`에서 선정하고, `ComplimentRewardSelection`에 확정 집계를 보존한다.
- 칭찬 등록·취소와 선정 확정은 교실 잠금으로 직렬화한다. 확정 후에는 원래 선정 결과를 사용한다.
- 칭찬 보상과 학급 전체 한눈에 보기의 평균 계산은 `Compliment.average_count`를 공유한다. 칭찬 0회 학생도 분모에 포함한다.
- 상세 정책은 [`weekly_monthly_compliment_rewards.md`](../specs/weekly_monthly_compliment_rewards.md)를 참고한다.

---

## 7. 테스트 우선순위

칭찬 기능에서 우선 테스트할 항목:

- 권한 있는 teacher만 create 가능한지
- 권한 없는 사용자 접근 차단
- 중복 요청 방지 동작
- 칭찬 생성 시 points가 정확히 1 증가하는지
- 실패 시 칭찬 생성과 points 증가가 함께 롤백되는지
- global admin의 당일 최신 칭찬 취소, 중복·오래된 요청 차단, points 불일치 및 삭제 실패 시 칭찬·points·활동 메모가 함께 보존되는지
- 동시에 취소하거나 지급과 취소가 겹쳐도 최신 칭찬 ID 검증과 점수 갱신이 일관되게 수행되는지

---

## 8. 관련 코드 위치

- `app/models/compliment.rb`
- `app/models/compliment_preset.rb`
- `app/services/compliment_kings/pick.rb`
- `app/controllers/compliments_controller.rb`
- `app/controllers/compliment_events_controller.rb`
- `app/controllers/compliment_templates_controller.rb`
- 관련 policy / request spec / service 객체(있다면)

---

## 9. Open Questions

- admin의 칭찬 생성 권한 범위 문구는 현재 코드 기준 확인 필요.

## 10. 문서 유지 원칙

- 현재 시스템 전체 요약은 `docs/architecture/current_system.md`에 둔다.
- 이 문서는 칭찬 생성, 중복 요청 방지, points 증가 등 상세 규칙을 유지한다.
