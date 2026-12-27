/// Seed vocabulary authored for viTek. These are editorial priorities, not measured frequencies.
/// Keep additions reviewable; coverage is evaluated separately from correctness.
enum BuiltinVocabulary {
    static let technicalTokens = """
    API SDK SQL HTTP HTTPS JSON OAuth2 Unicode UTF-8 CI/CD CPU GPU ANE RAM SSD URL URI HTML CSS XML
    REST GraphQL WebSocket TypeScript JavaScript Python Swift SwiftUI Kotlin Rust Docker Kubernetes
    PostgreSQL SQLite Redis Git GitHub GitLab Linux macOS iOS Xcode TCP IP DNS TLS SSL SSH JWT UUID
    ASCII UTF-16 YAML TOML CSV PDF NFC NFD SIMD CoreML AppKit UIKit FoundationModels
    XcodeGen WidgetKit SwiftData Observation TestFlight CloudKit Metal iPadOS watchOS visionOS
    """.split(whereSeparator: \.isWhitespace).map(String.init)

    static let entries: [VocabularyEntry] = {
        var result = """
        người những nhiều nhưng được đường đang trong trước trường thông thường thành thời thế thể theo thêm
        không khác khi chỉ cho chưa chính chương chuyển chuyện chuyên chúng chung chuẩn chất chọn chức chữ
        Việt việc viết với và vào vậy về văn vẫn vận vùng vừa vui vấn vị vì ví vững
        là lại làm lên lúc luôn lớn lần lời lợi lượng loại liệu liên lý lấy lưu lập
        một mọi mới muốn mình mức mục mình mà máy mạng mã mẫu mặt mang mạnh mở mỗi môi
        các cách cần cũng còn cùng cuộc cuối của có công còn cảm cấp câu cái càng cả cơ cộng
        dữ dụng dùng dự đến đều để điều định điểm được đời đổi đối đồng động đầu đưa đủ đúng điện
        học hành hàng hỏi hợp hoạt hoàn hội hướng hiểu hiện hình hệ hỗ hôm hơn hết hàm hiệu
        tốt tôi từng tự từ toàn tính tiến tiếp tiếng tìm tin tình tại tạo tên tác tăng tất tài tập tâm
        quả quan quản quá quyết quyền quy quỹ quốc quá khứ khả khoa khách khác kiểm kết kiến kinh kỹ khỏe
        sản sách sau sẽ sự số sở sống so sánh sử suất sinh sức sáng sửa siêu sâu
        bằng bạn bản bảo báo biết bình bên bộ bước bao bắt bền bối bốn bức bờ
        phần phải phân phát phép phương phòng phụ phù phức phong phối phạm phản phục pháp phí
        rất ra rằng riêng rồi rõ ràng rủi rút rừng
        năm ngày ngành ngay nhà nhóm nhỏ như nào này nơi nhận người nhu nhất nhanh nhờ nhập nghiên nhiệm
        ứng ưu ý yêu yếu an ăn anh ảnh áp ảo âm ấy ít ít ước ủy uống
        độ đa đạt đặt đó đóng đọc đơn đáng đoạn dân danh diện duy dịch doanh dành đầy đám dám
        kiểm khách khởi khai khái khoảng khối khung kết khoán khảo khám
        lượng luận luồng lược lực luật lịch lỗi lệnh lớp lần lời lúa
        truy truyền triển trực trạng trách trúc trung tri thức thực thiết thiếu thử thu thuận thương thị thuốc
        giảm giải giao giới giá giữ gian gì giám giờ gặp gần gọi ghi giỏi giai giáo
        vẹn vượt vết vệ vững vốn vật vòng
        nguồn ngữ nghiên nghiệm nguyên ngắn nghĩa nghề ngoài ngân ngược
        bán biển biến bệnh bảng báo buổi bài bại bậc
        tuần tháng phút giây năm sáng chiều tối đêm tuần tự xanh trắng đỏ
        mạnh mềm cứng rộng hẹp xa gần dễ khó an toàn ổn định
        cảm ơn chào xin hẹn gặp chúc mừng sẵn sàng
        bậc bắt buộc bớt bước biểu diễn biên bản bình luận bồi dưỡng bận bịu bất kỳ bổ sung bức xúc
        chắc chắn chậm trễ chấn chỉnh chẩn đoán chặt chẽ chế độ chính phủ chính sách chính tả chọn lọc chống lại chuẩn bị chứng minh chứng chỉ
        cải cách cải thiện cải tiến cân bằng cân nhắc cẩn thận cấp bách cấp độ cầu nối cấu hình chỉn chu chỉ số chi tiết chi phí
        cơ cấu cơ chế cơ hội cộng đồng cộng tác công bố công cụ công nghệ công nghiệp công thức củng cố cụ thể
        diễn biến diễn đàn diễn ra duyệt dự báo dự đoán dự kiến dự phòng dự thảo dẫn chứng dẫn đầu dễ dàng dính dáng
        đảm bảo đảm nhiệm đăng ký đăng nhập đánh dấu đánh giá đào tạo đáp ứng đãi ngộ đặc biệt đặc thù đề cập đề xuất đề tài
        điều chỉnh điều kiện điều tra định hướng định kỳ định lượng đối chiếu đối ngoại đối tác đối tượng đóng góp đông đảo đứng đầu
        gắn bó gắn kết gây dựng gần gũi ghé thăm giải pháp giải quyết giải thích giải trí giám định giám sát giảng dạy giao dịch giao tiếp
        giới hạn giới thiệu góp phần góp ý gồm có góc độ gốc rễ gọn gàng gửi gắm gương mẫu
        hạ tầng hạn chế hàng đầu hành chính hành động hành vi hấp dẫn hệ quả hẹn gặp hiện đại hiện tại hiệu quả hỗ trợ
        hội nhập hội thảo hội nghị hợp lý hợp pháp hợp tác hướng tới hưởng ứng hữu ích
        kèm theo kể cả kết cấu kết luận kết nối kết thúc khắc phục khẳng định khảo sát khắt khe khẩn trương
        khiếu nại khóa học khoảng cách khôi phục khuyến nghị khuôn khổ kiến nghị kinh doanh kinh tế kỹ lưỡng
        lãnh đạo lãng mạn lãng phí lập luận lập trình lệ thuộc lịch lãm lịch sử liên quan liên kết liên tục liệt kê lối sống lợi ích
        mạch lạc mang lại màu sắc mất mát mật độ miễn phí mô tả mô hình mục lục mục tiêu mượt mà
        nâng cao nâng cấp nắm bắt năng động năng lượng năng suất nảy sinh nền tảng nêu rõ
        ngăn chặn ngân hàng ngân sách nghề nghiệp nghiêm ngặt nghiêm túc nghiêng về ngôn ngữ nguồn gốc nguyên nhân nguyên tắc
        nhằm mục nhắc nhở nhân công nhân đạo nhân sự nhân viên nhận định nhận xét nhất quán nhịp độ nhu cầu
        nội bộ nội dung nộp bài nổi bật nổi tiếng nỗ lực nối tiếp nông nghiệp
        ổn định phạm vi phản ánh phản biện phản hồi phân bổ phân loại phân phối phân tích phần cứng phần mềm
        phát biểu phát hiện phát huy phát sinh phòng ngừa phù hợp phụ thuộc phức tạp phương án phương thức
        quảng bá quảng cáo quan điểm quan trọng quan tâm quá trình quy chế quy định quy mô quy trình quyết tâm
        rà soát rành mạch rèn luyện rộng rãi rõ rệt rút gọn rực rỡ
        sáng kiến sáng suốt sáng tạo sát sao sâu sắc sắc sảo sẵn lòng sắp xếp sáp nhập sinh hoạt sinh thái sơ suất súc tích sung sướng suốt đời
        tác động tác giả tài chính tài nguyên tài trợ tảng tải lên tải xuống tạm thời tăng trưởng tập trung tất yếu
        thách thức thay đổi thay thế tham gia tham khảo tham quan thân thiện thành lập thành tựu thảo luận thất bại
        thế hệ thiết lập thiết yếu thị trường thỏa mãn thống kê thói quen thuận lợi thúc đẩy thủ tục thuế suất thực hiện thực tế thương hiệu
        tiền tệ tiềm năng tiến bộ tiết kiệm tiêu chuẩn tiêu chí tiêu dùng tín hiệu tình huống
        tổ chức tối đa tối thiểu tối ưu tổng quan tổng thể trao đổi trải nghiệm trách nhiệm trang bị tranh luận trau chuốt trình bày
        trọng tâm trung tâm trung thực truyền tải truyền thông tuyển dụng tuân thủ tương đối tương tác tương ứng tự nhiên
        ưu tiên ưu điểm vận chuyển vận động vận hành vệ sinh vị trí ví dụ vốn có vượt trội
        xã hội xác định xác minh xác nhận xác suất xây dựng xem xét xét duyệt xếp hạng xử lý xuất bản xuất sắc xung quanh xu hướng
        """.split(whereSeparator: \.isWhitespace).map { VocabularyEntry(String($0), priority: 150) }
        // Everyday completions should not lose to a technical syllable merely because it
        // occurs inside a specialist phrase. Phrase evidence still has a much larger score.
        result += """
        người những nhiều được trong không trước trường thông thường thành thời theo chính chuyển chuyện
        chúng chuẩn chất việc viết văn với một mọi muốn mình các cách cần cũng cùng của công cảm
        dữ dụng dùng đến đều để điều định điểm đổi đối đồng động học hành hỏi hợp hướng hiện hình
        tốt tôi từng toàn tính tiến tiếp tiếng tìm tin tình tại tạo quan quản kiểm kết kiến kinh
        phần phải phân phát phương phù rất riêng rồi năm ngày ngành nhà nhóm như nhận nhất nhanh
        """.split(whereSeparator: \.isWhitespace).map { VocabularyEntry(String($0), priority: 400) }
        result += technicalTokens.map { VocabularyEntry($0, domain: .technology, priority: 240) }
        func phrases(_ text: String, _ domain: VocabularyDomain, priority: Int = 200) {
            result += text.split(separator: "\n").map { VocabularyEntry(String($0), domain: domain, priority: priority) }
        }
        phrases("""
        cơ sở dữ liệu
        trí tuệ nhân tạo
        học máy
        mã nguồn
        kiểm thử hồi quy
        kiểm thử tích hợp
        kiểm thử đơn vị
        giao diện lập trình
        bảo mật thông tin
        xác thực đa yếu tố
        phân tích dữ liệu
        hệ điều hành
        bộ nhớ đệm
        quản lý bộ nhớ
        ngôn ngữ lập trình
        kiến trúc phần mềm
        phát triển phần mềm
        triển khai ứng dụng
        xử lý bất đồng bộ
        điều kiện tranh chấp
        kiểm soát phiên bản
        mã hóa đầu cuối
        kết nối mạng
        tốc độ xử lý
        thời gian phản hồi
        quyền truy cập
        chuỗi ký tự
        cấu trúc dữ liệu
        thuật toán tìm kiếm
        giá trị trả về
        tham số đầu vào
        biến môi trường
        hàm bất đồng bộ
        con trỏ văn bản
        gợi ý từ
        gợi ý ngữ cảnh
        từ điển tiếng Việt
        xử lý ngôn ngữ tự nhiên
        dấu thanh tiếng Việt
        khôi phục dữ liệu
        sao lưu dữ liệu
        đồng bộ dữ liệu
        tính toàn vẹn dữ liệu
        máy chủ cơ sở dữ liệu
        mô hình ngôn ngữ
        mạng nơ ron
        bộ gõ tiếng Việt
        """, .technology, priority: 250)
        phrases("""
        quản lý dự án
        quản lý chất lượng
        đảm bảo chất lượng
        doanh thu thuần
        chi phí vận hành
        báo cáo tài chính
        dòng tiền
        chuỗi cung ứng
        hợp đồng lao động
        bảo hiểm xã hội
        báo cáo kết quả
        kết quả kinh doanh
        lợi nhuận sau thuế
        thuế giá trị gia tăng
        ngân hàng thương mại
        kế hoạch kinh doanh
        quản trị rủi ro
        dịch vụ khách hàng
        nguồn nhân lực
        vốn chủ sở hữu
        tăng trưởng kinh tế
        thị trường chứng khoán
        tài sản cố định
        hàng tồn kho
        năng lực cạnh tranh
        quản lý sản phẩm
        trải nghiệm người dùng
        quyền sở hữu trí tuệ
        điều khoản hợp đồng
        phát triển bền vững
        """, .business)
        phrases("""
        giáo dục đại học
        nghiên cứu khoa học
        phương pháp nghiên cứu
        phương pháp học tập
        chương trình đào tạo
        kết quả học tập
        kiểm tra đánh giá
        kiến thức cơ bản
        kỹ năng giao tiếp
        tư duy phản biện
        tài liệu tham khảo
        học sinh trung học
        học tập suốt đời
        chất lượng giáo dục
        luận văn tốt nghiệp
        """, .education)
        phrases("""
        chăm sóc sức khỏe
        khám sức khỏe
        sức khỏe tinh thần
        khám chữa bệnh
        bệnh viện
        bệnh nhân
        bác sĩ chuyên khoa
        phác đồ điều trị
        điều trị nội trú
        điều trị ngoại trú
        hồ sơ bệnh án
        bảo hiểm y tế
        cơ sở y tế
        chẩn đoán hình ảnh
        triệu chứng lâm sàng
        xét nghiệm máu
        phòng chống dịch bệnh
        chế độ dinh dưỡng
        hoạt động thể chất
        hệ miễn dịch
        huyết áp cao
        nhịp tim
        """, .health)
        phrases("""
        bảo vệ môi trường
        biến đổi khí hậu
        năng lượng tái tạo
        năng lượng mặt trời
        phát thải khí nhà kính
        đa dạng sinh học
        tài nguyên thiên nhiên
        xác suất thống kê
        phương trình vi phân
        phân tử hữu cơ
        nguyên tử hydro
        dữ liệu thực nghiệm
        độ chính xác
        sai số đo lường
        chu kỳ tế bào
        """, .science)
        phrases("""
        cảm ơn
        rất cảm ơn
        chúc mừng
        hẹn gặp lại
        hôm nay
        ngày mai
        ngày hôm qua
        buổi sáng
        buổi chiều
        buổi tối
        thời tiết hôm nay
        mọi người
        cuộc sống
        gia đình
        công việc
        thời gian
        có thể
        không thể
        chúng tôi
        chúng ta
        các bạn
        làm việc
        nghỉ ngơi
        sẵn sàng
        an toàn
        rõ ràng
        phù hợp
        lựa chọn
        quyết định
        cảm ơn bạn
        cảm ơn nhiều
        trân trọng cảm ơn
        xin lỗi vì sự bất tiện
        chúc cuối tuần vui vẻ
        chúc mừng năm mới
        chúc mừng sinh nhật
        để mình kiểm tra
        gửi bạn tài liệu
        cập nhật tiến độ
        họp trực tuyến
        lịch họp hôm nay
        kế hoạch tuần tới
        phản hồi sớm nhé
        đồng ý với đề xuất
        cần hỗ trợ thêm
        giao diện người dùng
        trải nghiệm người dùng
        tối ưu hiệu năng
        bản phát hành mới
        tự động hóa kiểm tra
        sửa lỗi hiển thị
        đồng bộ đám mây
        bàn phím tiếng Việt
        phím tắt hệ thống
        chúc bạn ngày mới vui vẻ
        hoàn thành đúng hạn
        báo cáo tuần này
        tổng hợp thông tin
        xác nhận lịch hẹn
        gửi lời cảm ơn
        làm việc từ xa
        phát triển mã nguồn mở
        gõ tiếng Việt nhanh
        kiểm tra chính tả
        từ điển cá nhân
        chuyển mã văn bản
        bảo vệ quyền riêng tư
        cập nhật phiên bản mới
        hướng dẫn sử dụng
        thông báo hệ thống
        mật khẩu bảo mật
        tài khoản cá nhân
        kết nối ổn định
        chia sẻ màn hình
        ghi chú cuộc họp
        danh sách công việc
        mở rộng tính năng
        trạng thái hoạt động
        tìm kiếm nhanh chóng
        """, .general)
        // Extended everyday conversation, office, travel, and customer-care phrases (project-authored).
        phrases("""
        chúc bạn buổi sáng tốt lành
        cảm ơn bạn đã hỗ trợ
        mong nhận được phản hồi
        mình sẽ gửi lại sớm
        bạn xem giúp mình nhé
        cho mình hỏi một chút
        hôm nay trời đẹp quá
        cuối tuần này đi đâu
        hẹn gặp bạn ngày mai
        để mình kiểm tra lại
        xin lỗi vì đã trả lời trễ
        không có gì đâu bạn
        mọi chuyện đều ổn cả
        cố gắng lên nhé
        giữ gìn sức khỏe nhé
        đi đường cẩn thận
        ăn uống đầy đủ nhé
        ngủ ngon nhé bạn
        chúc một ngày vui vẻ
        thời gian trôi nhanh quá
        lâu rồi không gặp
        rất vui được gặp bạn
        hân hạnh được hợp tác
        chúc dự án thành công
        """, .general, priority: 180)
        phrases("""
        đính kèm tài liệu
        gửi qua email
        xác nhận đơn hàng
        xuất hóa đơn đỏ
        mã số thuế
        chuyển khoản ngân hàng
        số tài khoản ngân hàng
        thanh toán trực tuyến
        thanh toán khi nhận hàng
        giao hàng nhanh chóng
        biên bản cuộc họp
        lịch trình làm việc
        phân công công việc
        đánh giá hiệu suất
        tổng kết cuối năm
        kế hoạch quý tới
        báo cáo tiến độ
        đề xuất ngân sách
        hợp tác lâu dài
        thỏa thuận bảo mật
        quy trình làm việc
        chăm sóc khách hàng
        giải quyết khiếu nại
        chính sách bảo hành
        chính sách đổi trả
        tư vấn miễn phí
        đặt lịch hẹn trước
        ưu đãi đặc biệt
        giảm giá cuối tuần
        miễn phí vận chuyển
        """, .business, priority: 200)
        phrases("""
        môi trường phát triển
        môi trường sản xuất
        triển khai liên tục
        tích hợp liên tục
        kiểm tra hiệu năng
        giảm độ trễ
        tăng tốc độ xử lý
        tối ưu bộ nhớ
        sao lưu tự động
        khôi phục hệ thống
        phân quyền người dùng
        chứng chỉ bảo mật
        nhật ký hệ thống
        giám sát hệ thống
        cảnh báo sự cố
        xử lý ngoại lệ
        tài liệu kỹ thuật
        yêu cầu thay đổi
        đánh giá mã nguồn
        gộp nhánh chính
        phát hành phiên bản
        kiểm thử tự động
        kiểm thử chấp nhận
        thiết kế giao diện
        trải nghiệm di động
        tương thích đa nền tảng
        điện toán đám mây
        cơ sở dữ liệu phân tán
        kiến trúc vi dịch vụ
        hệ thống hàng đợi
        """, .technology, priority: 230)
        phrases("""
        du lịch nghỉ dưỡng
        đặt vé máy bay
        đặt phòng khách sạn
        điểm đến hấp dẫn
        ẩm thực đường phố
        quán cà phê đẹp
        phương tiện công cộng
        bản đồ chỉ đường
        thủ tục nhập cảnh
        bảo hiểm du lịch
        hành lý xách tay
        lịch trình tham quan
        """, .general, priority: 160)
        phrases("""
        đăng ký khóa học
        nộp bài tập đúng hạn
        lịch thi học kỳ
        tài liệu học tập
        thư viện trực tuyến
        giảng viên hướng dẫn
        đề tài nghiên cứu
        bài kiểm tra giữa kỳ
        bài thi cuối kỳ
        chứng chỉ hoàn thành
        học bổng toàn phần
        trao đổi sinh viên
        """, .education, priority: 180)
        phrases("""
        đặt lịch khám bệnh
        kết quả xét nghiệm
        đơn thuốc điều trị
        theo dõi huyết áp
        tập thể dục mỗi ngày
        uống đủ nước mỗi ngày
        nghỉ ngơi hợp lý
        khám sức khỏe định kỳ
        bệnh viện đa khoa
        phòng khám chuyên khoa
        tư vấn dinh dưỡng
        tiêm chủng phòng bệnh
        """, .health, priority: 180)
        // Clean-room everyday 2-syllable Vietnamese compounds (standard spelling & daily prose).
        phrases("""
        thông báo
        giải quyết
        hoạt động
        thực hiện
        đánh giá
        cải thiện
        tổ chức
        cộng đồng
        xã hội
        chính phủ
        nhân viên
        lãnh đạo
        trách nhiệm
        mục tiêu
        nhu cầu
        dịch vụ
        sản phẩm
        thương hiệu
        đầu tư
        công nghệ
        kỹ thuật
        giải pháp
        kết nối
        tương tác
        chất lượng
        hiệu quả
        an ninh
        pháp luật
        quy định
        tiêu chuẩn
        nguyên tắc
        thủ tục
        hồ sơ
        tài liệu
        chỉnh sửa
        phản ánh
        đóng góp
        hợp tác
        kết luận
        nhận xét
        bình luận
        thảo luận
        trình bày
        giới thiệu
        hướng dẫn
        đào tạo
        kinh nghiệm
        kỹ năng
        kiến thức
        khả năng
        năng lực
        thành công
        thất bại
        khó khăn
        thuận lợi
        cơ hội
        thách thức
        giải thích
        chứng minh
        xác minh
        phân tích
        tổng hợp
        so sánh
        đối chiếu
        vận hành
        bảo trì
        nâng cấp
        tối ưu
        mở rộng
        điều chỉnh
        khắc phục
        kiểm soát
        giám sát
        theo dõi
        chính tả
        ngữ pháp
        từ vựng
        văn bản
        câu hỏi
        câu trả lời
        nỗ lực
        sửa chữa
        chỉn chu
        rành mạch
        nghiêm ngặt
        khắt khe
        lãng mạn
        xuất sắc
        súc tích
        bổ sung
        sáp nhập
        xử lý
        sắp xếp
        chính xác
        xác suất
        chẩn đoán
        trau chuốt
        trường hợp
        chia sẻ
        xây dựng
        đường sá
        trăn trở
        chậm trễ
        giục giã
        xứng đáng
        cọ xát
        xúc phạm
        dư dả
        suôn sẻ
        xôn xao
        độc giả
        truyền thuyết
        giành giật
        dành dụm
        tham quan
        bàng hoàng
        sung sướng
        rục rịch
        vô hình trung
        sẵn lòng
        bảo đảm
        chắc chắn
        rõ rệt
        khẳng định
        thảo mãn
        nhất quán
        minh bạch
        chủ động
        tích cực
        sáng tạo
        linh hoạt
        bền vững
        đáng tin
        kịp thời
        chặt chẽ
        sắc sảo
        tinh tế
        thân thiện
        tiện lợi
        gọn gàng
        chuẩn xác
        ngắn gọn
        cụ thể
        chi tiết
        toàn diện
        liên tục
        thường xuyên
        ổn thỏa
        êm ái
        mượt mà
        trôi chảy
        nhanh chóng
        dễ hiểu
        khái quát
        đặc biệt
        phổ biến
        quan trọng
        cần thiết
        hữu ích
        mạnh mẽ
        tự nhiên
        độc lập
        linh động
        khẩn trương
        cẩn thận
        trung thực
        tôn trọng
        lịch sự
        tử tế
        cởi mở
        chân thành
        nhiệt tình
        tận tâm
        kiên nhẫn
        vui vẻ
        thoải mái
        hài lòng
        hạnh phúc
        tự hào
        yên tâm
        tuyệt vời
        ấn tượng
        xuất hiện
        thay đổi
        cập nhật
        đăng nhập
        đăng ký
        xác nhận
        từ chối
        chấp nhận
        đồng ý
        phản hồi
        liên hệ
        giao tiếp
        trao đổi
        kết hợp
        phối hợp
        tham gia
        hỗ trợ
        giúp đỡ
        phục vụ
        cung cấp
        phân phối
        vận chuyển
        giao nhận
        lưu trữ
        sao lưu
        đồng bộ
        khôi phục
        bảo vệ
        ngăn chặn
        giảm thiểu
        gia tăng
        tăng trưởng
        mở mang
        đề xuất
        đề nghị
        kiến nghị
        góp ý
        tư vấn
        giải đáp
        phê duyệt
        từ biệt
        tạm biệt
        cảm thông
        biết ơn
        trân trọng
        cố gắng
        kiên trì
        phấn đấu
        rèn luyện
        trau dồi
        học hỏi
        ứng dụng
        áp dụng
        triển khai
        hoàn thiện
        hoàn thành
        kết thúc
        bắt đầu
        tiếp tục
        tạm dừng
        hủy bỏ
        kiểm tra
        rà soát
        điều tra
        khảo sát
        nghiên cứu
        thử nghiệm
        thống kê
        tổng kết
        báo cáo
        biên soạn
        dịch thuật
        chuyển đổi
        xuất bản
        phát hành
        phát triển
        xây lắp
        thiết kế
        lập trình
        biên dịch
        tích hợp
        tự động
        số hóa
        mã hóa
        giải mã
        bảo mật
        xác thực
        phân quyền
        tải về
        tải lên
        cài đặt
        gỡ bỏ
        khởi động
        tắt máy
        đặt lại
        làm mới
        """, .general, priority: 190)
        // Complete everyday, office, finance, legal, tech, and daily-life 3–5 word phrases.
        phrases("""
        rất cảm ơn bạn
        xin lỗi vì sự chậm trễ
        xin lỗi đã làm phiền
        cho em hỏi chút ạ
        cho anh hỏi một chút
        cho chị hỏi chút nhé
        bạn cho mình hỏi
        kính gửi quý khách hàng
        kính chào quý khách
        chúc anh chị ngày mới vui vẻ
        chúc bạn buổi tối tốt lành
        chúc cuối tuần thật vui
        mình đã nhận được rồi
        em đã gửi lại rồi ạ
        bạn kiểm tra lại giúp mình
        có gì báo mình nhé
        khi nào xong thì báo
        mình đang trên đường tới
        hẹn gặp lại vào ngày mai
        giữ liên lạc nhé bạn
        mọi việc vẫn ổn cả
        mình sẽ phản hồi sớm
        để mình xem lại đã
        bạn chờ một chút nhé
        rất mong nhận được phản hồi
        chúng tôi luôn sẵn sàng hỗ trợ
        vui lòng giữ máy
        chúc mừng thành công mới
        chúc gia đình mạnh khỏe
        bạn ăn cơm chưa
        hôm nay bận không bạn
        cuối tuần rảnh không
        mai gặp nhau ở đâu
        thời tiết mát mẻ quá
        đường hôm nay hơi kẹt
        cố lên sắp xong rồi
        ngủ sớm giữ sức khỏe
        chúc bạn ngủ ngon
        đi làm cẩn thận nhé
        về tới nhà chưa
        nhắn lại cho mình nhé
        gọi lại cho mình sau
        tiện lúc nào gọi mình
        đang họp chút gọi lại
        hôm nay làm việc thế nào
        """, .general, priority: 185)
        phrases("""
        báo cáo tổng kết tuần
        báo cáo kết quả tháng
        kế hoạch triển khai dự án
        tiến độ thực hiện dự án
        phân tích yêu cầu nghiệp vụ
        kiểm soát chất lượng sản phẩm
        nâng cao trải nghiệm khách hàng
        tối ưu chi phí vận hành
        mở rộng thị trường mới
        xây dựng chiến lược dài hạn
        ký kết hợp đồng hợp tác
        gia hạn hợp đồng lao động
        thanh lý hợp đồng dịch vụ
        xuất hóa đơn điện tử
        đối chiếu công nợ định kỳ
        xác nhận chuyển khoản thành công
        phê duyệt đề xuất mua sắm
        bàn giao hồ sơ chứng từ
        quyết toán thuế cuối năm
        báo cáo tài chính quý
        chính sách bảo mật thông tin
        điều khoản và điều kiện
        quyền lợi của người lao động
        trách nhiệm của các bên
        phương án xử lý rủi ro
        biện pháp khắc phục sự cố
        tổng hợp ý kiến đóng góp
        đánh giá hiệu quả công việc
        đào tạo nhân viên mới
        tuyển dụng nhân sự chất lượng
        """, .business, priority: 205)
        phrases("""
        giải pháp công nghệ thông tin
        tối ưu hóa hiệu năng
        giảm thời gian phản hồi
        xử lý lỗi chính tả
        hoàn thiện tài liệu kỹ thuật
        nâng cấp phiên bản mới
        bảo vệ dữ liệu cá nhân
        đồng bộ dữ liệu đa nền tảng
        mã nguồn mở giấy phép MIT
        bộ gõ tiếng Việt đa nền tảng
        kiểm thử đơn vị tự động
        kiểm thử tích hợp hệ thống
        phát triển ứng dụng di động
        thiết kế giao diện tối giản
        kiến trúc hướng dịch vụ
        phân tích nhật ký hệ thống
        giám sát hiệu năng máy chủ
        sao lưu dữ liệu định kỳ
        khôi phục cài đặt gốc
        xác thực hai yếu tố
        quản lý kho lưu trữ
        tối ưu dung lượng bộ nhớ
        cập nhật bản vá bảo mật
        tăng cường độ ổn định
        tương thích bàn phím cứng
        """, .technology, priority: 235)
        phrases("""
        xây dựng thói quen đọc sách
        phát triển kỹ năng mềm
        chuẩn bị cho kỳ thi
        nâng cao trình độ chuyên môn
        tổng hợp kiến thức trọng tâm
        hoàn thành bài tập về nhà
        bảo vệ đề tài tốt nghiệp
        công bố kết quả nghiên cứu
        tổ chức hội thảo khoa học
        học bổng du học quốc tế
        """, .education, priority: 185)
        phrases("""
        giữ gìn sức khỏe tinh thần
        xây dựng chế độ ăn uống lành mạnh
        tập thể dục thường xuyên
        khám sức khỏe tổng quát định kỳ
        tuân thủ phác đồ điều trị
        phòng bệnh hơn chữa bệnh
        bổ sung đầy đủ vitamin
        ngủ đủ giấc mỗi ngày
        theo dõi chỉ số sức khỏe
        tư vấn bác sĩ chuyên khoa
        """, .health, priority: 185)
        phrases("""
        phát triển năng lượng xanh
        giảm phát thải khí carbon
        tái chế rác thải nhựa
        bảo tồn nguồn nước sạch
        phân tích số liệu thống kê
        kiểm định giả thuyết khoa học
        mô phỏng hệ thống phức tạp
        đánh giá tác động môi trường
        """, .science, priority: 185)
        return result
    }()
}
