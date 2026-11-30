# Tài liệu tham khảo Setup OpenBot + OpenCode CLI + pstack (theo Mindset của Lauren Tan)

> **Mục đích:** Tài liệu này chắt lọc phương pháp làm việc và tư duy kỹ thuật từ thư mục gốc `1-originals/` của Lauren Tan (`@poteto`), chuyển hóa sang kiến trúc **OpenBot + OpenCode CLI + `pstack`** (học **cách làm & mindset**, không sao chép công cụ riêng của Grok Bot hay Cursor).

---

## 1. Kiến trúc tổng thể: Outer Loop vs. Inner Loop

Lauren Tan tách hệ thống làm việc thành 2 vòng lặp rõ ràng (`talks/O_zcc6Xl12g.md` 15:26–16:56; `doLKqG8TefU@28:13–29:07`; `xZ5TEaleUdg@33:35–34:34`):

```
[ Con người / Sự kiện thực tế ]
        │
        ▼
┌───────────────────────────────────────────────────────────┐
│ OUTER LOOP: OpenBot (Chief of Staff, Social/Routine Bots) │
│ - Thu thập context, làm rõ Goal & Intent với user         │
│ - Điều phối dự án, chia việc, theo dõi tiến độ            │
│ - KHÔNG tự ngồi viết code                                 │
└───────────────────────────────────────────────────────────┘
        │  Giao Goal + Done Check + Proof Wanted
        ▼
┌───────────────────────────────────────────────────────────┐
│ INNER LOOP: Engineering Lead Bot ──► OpenCode CLI + pstack│
│ - Tự khám phá codebase (codebase = source of truth)       │
│ - Viết code, tự chạy Verification CLI để tự sửa đến đạt   │
│ - Trả về bằng chứng trực quan (không bắt user đọc code)   │
└───────────────────────────────────────────────────────────┘
```

### Nguyên tắc sống còn trước khi tự động hóa
- **Inner loop phải sạch trước khi xây Outer loop:** *"If your inner coding loop produces slop, then automating that loop just produces more slop and you need to throw more and more tokens at the problem."* (`talks/O_zcc6Xl12g.md` 15:52).
- **Sửa môi trường trước, nhắc bằng lời sau:** Mỗi khi agent làm sai, ưu tiên vá vào codebase/hạ tầng (types, lint rules, cấu trúc thư mục, verification skill) để lỗi đó không thể lặp lại, thay vì cố nhắc nhở dài dòng trong prompt (`x/2106542593656111276`, `x/2111133080526495985`).
- **Tách bot điều phối khỏi phiên code:** Trong bài viết `Guide to pstack, Part 1`, Lauren nhấn mạnh bot không nên tự làm việc code trực tiếp mà nên gọi coding agent riêng, giúp bot rảnh tay làm việc khác và giữ context window sạch sẽ (`lauren-articles.md`).

---

## 2. Dùng OpenCode CLI + `pstack`: Có dùng `poteto-mode` và `poteto-agent` không?

**Câu trả lời: CÓ — dùng cả hai đúng theo phân tầng của `pstack`, nhưng cần map lại adapter cho OpenCode CLI.**

### Phân biệt vai trò (`pstack/skills/poteto-mode/SKILL.md`, `pstack/agents/poteto-agent.md`)
| Thành phần | Vai trò thực tế | Cách dùng với OpenCode CLI |
| :--- | :--- | :--- |
| **`poteto-mode`** | **Orchestrator cấp session** (entry point). Khớp task vào 1 trong 22 playbooks (`bug-fix`, `feature`, `hillclimb`, `shipping`...), tạo todolist, đọc các `principle-*` và điều phối các bước. | Khi OpenBot gọi OpenCode CLI cho một job kỹ thuật, phiên OpenCode chính chạy theo `poteto-mode/SKILL.md` (truyền đường dẫn tuyệt đối để đọc trực tiếp nếu harness không hỗ trợ slash `/poteto-mode`). |
| **`poteto-agent`** | **Subagent thực thi (delegate)** được `poteto-mode` gọi ra bên trong một bước của playbook để viết code hoặc làm helper. **Không** dùng `poteto-agent` làm runner chính thay cho `poteto-mode`. | Phải chỉnh/map lại 3 điểm kỹ thuật khi chạy ngoài Cursor (theo mẫu `pstack/docs/harness/claude-code.md`). |

### 4 điểm phải thích nghi khi bỏ Cursor sang OpenCode CLI (`pstack/docs/harness/claude-code.md`)
1. **Map Model Slug:** `poteto-agent.md` hardcode model slug của Cursor (`claude-opus-5-5-xhigh-fast`). Khi chạy trên OpenCode CLI, phải override hoặc map sang model slug hợp lệ của OpenCode (hoặc dùng subagent mặc định kế thừa model phiên chính).
2. **Truyền đường dẫn tuyệt đối:** Nếu không có đường dẫn từ parent, `poteto-agent.md` tự tìm trong `~/.cursor/plugins/`. Do đó, `poteto-mode` khi gọi delegate phải luôn truyền **đường dẫn tuyệt đối** tới `worker.md` và `poteto-mode/SKILL.md`.
3. **Map tên Tool & Isolation:** Các khái niệm của Cursor (`Task`, `AskQuestion`, `environment: "cloud"`) chuyển thành cơ chế tương ứng của OpenCode CLI + `git worktree` cục bộ để chạy song song nhiều agent mà không đè file nhau.
4. **Bỏ qua tính năng độc quyền của Cursor:** Bỏ qua Cursor Automations, Bugbot, Cursor cloud dashboard (thay bằng OpenBot routines + `gh`/`git` CLI).

---

## 3. Hệ thống Bot: Số lượng & Nhiệm vụ của Bot Engineering Lead

### Lauren Tan có bao nhiêu bot?
Trong `doLKqG8TefU@09:33–09:38`, Lauren cho biết cô có **"khoảng 12 bot" (`12-ish bots`)**. Các bot/vai trò được nêu cụ thể trong `1-originals/` gồm:
1. **Chief of Staff:** Đầu mối chính Lauren trò chuyện hằng ngày để bàn việc lớn, lên kế hoạch sơ bộ và chuyển giao xuống Engineering Lead (`xZ5TEaleUdg@18:50`, `25:33`, `27:27`).
2. **Matcha (Engineering Lead):** Chỉ huy đội ngũ kỹ thuật (`xZ5TEaleUdg@19:36`, `25:41`).
3. **3–4 Engineer Bots:** Nằm dưới quyền Matcha, chuyên gọi coding agent để thực thi code (`xZ5TEaleUdg@25:23–26:18`).
4. **Potato (Social Bot):** Chạy routine mỗi ~30 phút quét mentions trên X, gom bug report / phản hồi người dùng rồi đẩy sang cho Matcha xử lý (`xZ5TEaleUdg@32:57–34:34`).
5. **Dr. Eggbot (Bot Designer):** Chuyên thiết kế bot mới với chuẩn kỹ thuật cao; có routine đọc lại lịch sử chat của tất cả bot khác để phát hiện hành vi tệ, gợi ý thêm skill và tối ưu token cho routine (`xZ5TEaleUdg@18:10`, `20:01–21:25`).
6. **TinkerBot:** Template biến bất kỳ MCP server hoặc API nào thành custom tool/plugin cho bot (`doLKqG8TefU@22:40`).
7. **Crumb:** Bot chạy trên máy cá nhân để rà soát dung lượng ổ cứng và dọn file (`xZ5TEaleUdg@15:39`).
8. **Suki (Personal Assistant):** Đặt vé máy bay/khách sạn (Navan), đặt lại đồ Amazon, nhắc ăn trưa và đặt DoorDash (`xZ5TEaleUdg@21:30–25:12`).

> **Gợi ý cho setup OpenBot của bạn:** Bạn không cần dựng đủ 12 bot ngay từ đầu. Cốt lõi cho luồng làm việc phần mềm chỉ cần: **Chief of Staff** (outer loop giao tiếp với bạn) → **Engineering Lead** (điều phối kỹ thuật) → **OpenCode CLI + `pstack`** (inner loop thực thi).

### Nhiệm vụ của Bot Engineering Lead (`Matcha`)
Theo `xZ5TEaleUdg@25:41–28:39` và `34:12–34:34`, Bot Engineering Lead có 4 nhiệm vụ cốt lõi:
1. **Tuyệt đối không tự làm việc tay chân:** System prompt của Eng Lead quy định rõ *"never do work on your own and always delegate"*. Nó chỉ chia nhỏ bài toán, giao cho coding agents/engineer bots và giám sát.
2. **Nhận Goal từ Chief of Staff hoặc Outer Loop:** Biến yêu cầu cấp cao (hoặc bug report từ user) thành đề xuất thiết kế (*design proposal*) hoặc các task nhỏ chạy song song.
3. **Điều phối chạy song song:** Thay vì tự chạy 1 phiên chat bị block, nó spawn nhiều phiên coding agent (ở đây là OpenCode CLI trên các `git worktree` riêng) với model/mức suy luận phù hợp từng task.
4. **Gác cổng chất lượng (Review & Eval Gate):** Kiểm tra xem kết quả và bằng chứng trả về có thực sự đạt **Goal & Intent** ban đầu hay chưa; chỉ khi đạt mới cho merge/land (`xZ5TEaleUdg@17:26–17:50`).

---

## 4. Thiết kế Bot Chief of Staff: Hỏi làm rõ Context & Intent, chỉ giao Goal

Lauren chỉ ra **2 lỗi phổ biến nhất** khiến agent thông minh làm sai (`lauren-articles.md`):
1. **Không hiểu hết Intent** do đề bài mơ hồ hoặc người dùng nhầm *quy trình (process)* thành *mục tiêu (goal)*.
2. **Thiếu Context** để làm đúng ngay từ đầu.

### Quy trình làm việc của Chief of Staff trước khi giao cho Engineering Lead
1. **Phỏng vấn làm rõ Goal & Tiêu chí đúng/sai** (`lauren-articles.md` lines 21–38):
   - Hỏi từng câu ngắn (nếu chưa rõ) để tách bạch: *Kết quả cuối cùng bạn muốn là gì?* (Goal), *Lấy dữ liệu/sự thật từ nguồn nào?*, *Làm sao biết là đã xong và đúng?* (Done check), và *Trường hợp nào cần dừng lại hỏi con người?*
2. **Khóa hiểu nhầm bằng kỹ thuật `/in-your-own-words`** (`x/2104744961904394699`, `x/2110047236369547621`):
   - Trước khi chuyển việc sang Engineering Lead, Chief of Staff bắt buộc phải **tóm tắt lại bằng ngôn ngữ tự nhiên** mục tiêu và vấn đề người dùng đang muốn giải quyết để người dùng xác nhận. Điều này giúp chặn đứng hướng đi sai trước khi tốn 1 dòng code nào.
3. **Đóng gói Handoff cho Engineering Lead (Chỉ giao Goal, không cầm tay chỉ việc):**
   - Áp dụng đúng chuẩn prompt tối đa 5 mục trong `pstack/docs/guide/02-poteto-mode.md`:
     1. **Goal:** Kết quả cuối cùng cần đạt (không mô tả cách code).
     2. **Pass/Fail Done Check:** Tiêu chí phân định đạt / trượt.
     3. **Proof Wanted:** Loại bằng chứng cần nộp lại cho user.
     4. **Known Context:** Chỉ đưa sự thật đã xác minh; **không** nhồi giả thuyết đoán mò của người dùng khiến agent bị dẫn sai đường (`lauren-articles.md` line 86).
     5. **Real Constraints:** Ràng buộc thật sự (ví dụ: *"tái hiện lỗi trước khi sửa"*, *"không sửa API công khai"*).
   - **Tuyệt đối không liệt kê tên skill hay chỉ đạo từng bước sửa file nào.** Để Engineering Lead và OpenCode (`poteto-mode`) **tự khám phá codebase** (vì codebase là *source of truth* — `lauren-articles.md` line 65) và tự giải đáp câu hỏi mở bằng **prototype/thử nghiệm thực tế** thay vì hỏi lại con người (`x/2111133080526495985`).

---

## 5. Verification Skill CLI, Tự chứng minh & Không chạy check lặp lại

### Verification Skill & CLI ("Build the Lever")
Lauren xem Verification Skill là **hạ tầng trọng yếu** (*critical infrastructure*), thứ quyết định agent có thể tự chạy khép kín mà không cần con người canh chừng hay không (`lauren-articles.md` lines 57–64; `talks/O_zcc6Xl12g.md` 10:17–10:50):
- **Verification CLI:** Thay vì để agent mỗi lần lại viết script tạm bợ (tốn token, dễ sai), hãy đóng gói thao tác chạy, điều khiển và kiểm tra app thành một CLI nhỏ gọn dành riêng cho agent (có `--help` rõ ràng, `--dry-run`, output JSON — ví dụ: `app aria-click`, `app snapshot`, `app screenshot proof.png`).
- **Feature Map ("Materialized Memory"):** Lưu bản đồ các tính năng dưới góc nhìn người dùng (`verify-<app>/features/`) gồm: tính năng gì tồn tại, cách người dùng đi tới đó, cách CLI điều khiển, dấu hiệu chứng minh chạy đúng, và các lỗi vặt (*gotchas*). Agent tự cập nhật Feature Map ngay trong PR sửa tính năng đó, và có routine định kỳ kiểm tra đồng bộ (`x/2082874054483255805`, `x/2094492951934304568`).
- **Cấu trúc chuẩn 5 phần của skill `verify-<app>/SKILL.md`** (`pstack/skills/create-verification-skill/SKILL.md`):
  1. `Launch` (khởi chạy app/môi trường sạch)
  2. `Doctor` (kiểm tra sức khỏe môi trường trước khi test)
  3. `Drive` (kịch bản điều khiển app như người dùng thật)
  4. `Evidence` (thu thập bằng chứng)
  5. `Cleanup` (chỉ tắt tiến trình do lần chạy đó tạo ra; **tuyệt đối không xóa file bằng chứng**).

### Tự chứng minh làm đúng target (`principle-prove-it-works`, `06-verify-and-ship.md`)
- **"It compiles" hay lời tự báo cáo KHÔNG phải bằng chứng.** Phải kiểm tra trực tiếp trên sản phẩm thật (chạy lệnh thật, thao tác UI thật, đọc lại giá trị đã lưu).
- Nếu check lỗi, phải nghi ngờ cách đo/quan sát trước khi kết luận về hệ thống. Nếu không thể xác minh được, phải báo thẳng `"inconclusive"` kèm lệnh đã chạy, không được nói dối là đã pass.

### Quy tắc KHÔNG chạy check lặp lại khi không có thông tin mới
Trích xuất trực tiếp từ các playbook của `pstack`:
- **`session-pickup.md`:** Không chạy lại repro cũ hoặc làm lại phần việc đã hoàn thành (*"do not re-run the prior repro or redo completed work"*).
- **`autopilot-full.md`:** Bộ verification đầy đủ chỉ chạy **1 lần** ở bản code-ready; chỉ chạy lại nếu có thay đổi hành vi mới, thiết kế lại, hoặc diff lớn (sửa nhỏ/rebase chỉ chạy 1 verifier; sửa văn bản/docs thì không chạy lại).
- **`shipping.md`:** Sau khi rebase, so sánh `git patch-id`; nếu chỉ khác ở test/docs/lint config và build output khớp, giữ nguyên kết quả verify cũ.
- **`trace-forensics.md`:** *"The artifact is a fixed dataset, read it, don't re-run it."*

---

## 6. Chuẩn Bằng chứng (Evidence) theo từng Job — Dành cho Newbie không biết đọc code

Trong `talks/O_zcc6Xl12g.md` (09:49–10:15, 13:01–13:16), Lauren chia sẻ quy trình review của đội cô đã thu gọn thành **xem verification artifacts** thay vì đọc từng dòng code. Với người không đọc code, mọi báo cáo bàn giao từ Engineering Lead/OpenCode phải quy về **bằng chứng trực quan & ngôn ngữ đời thường** (`/unslop`, `/bro`):

| Loại Job | Bằng chứng bắt buộc trả về cho User |
| :--- | :--- |
| **UI / Giao diện / Web / Desktop App** | **Video quay màn hình** (hoặc chuỗi **Screenshot** trước/sau) ghi lại cảnh agent tự bấm và dùng app như người thật + **Statechart/Diagram** luồng hoạt động dưới góc nhìn người dùng (`talks/O_zcc6Xl12g.md`, `doLKqG8TefU@28:52`). |
| **CLI / Script / Automation** | **Lệnh đã chạy thực tế + Output thật** (hoặc bảng tóm tắt JSON dễ hiểu) chứng minh kịch bản chạy thành công từ đầu đến cuối (`06-verify-and-ship.md`). |
| **Sửa lỗi (Bug Fix)** | 2 bằng chứng đối chiếu: **(1) Bằng chứng lỗi xảy ra trước khi sửa** (ảnh/video/log) → **(2) Bằng chứng lỗi đã hết sau khi sửa** trên đúng kịch bản đó (`x/2047063325180301558`). |
| **Tối ưu tốc độ / Hiệu năng** | **Số đo Trước vs. Sau** dễ hiểu (giây, MB RAM, tác động thực tế tới trải nghiệm người dùng), đã được kiểm tra chéo qua `/benchmark-checklist` (`06-verify-and-ship.md`). |
| **Lưu dữ liệu / Database / File** | **Đọc lại giá trị thực tế** đã được ghi trong DB/file sau khi chạy xong (chứng minh dữ liệu thực sự nằm ở đó, không chỉ là API báo `200 OK`) (`lauren-articles.md` line 33, `06-verify-and-ship.md`). |

### Mẫu báo cáo bàn giao chuẩn cho Newbie (không có diff code)
1. **Mục tiêu ban đầu (Goal):** Nhắc lại ngắn gọn 1–2 câu.
2. **Kết quả:** Đạt / Chưa đạt / Không kết luận được (`inconclusive`).
3. **Bằng chứng đính kèm:** Link file video, ảnh chụp màn hình, sơ đồ luồng, hoặc output thực tế kèm giải thích 1 câu bằng tiếng Việt bình dân rằng bằng chứng đó chứng minh điều gì.
