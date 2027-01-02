import SwiftUI
/// 이미지 한 장의 썸네일을 표시하는 작은 뷰입니다.
struct ThumbnailView: View {
    @Environment(\.displayScale) private var displayScale: CGFloat
    let imageFile: ImageFile
    @State private var loadedThumbnail: Image?
    
    var body: some View {
        content
            .task(id: displayScale) {
                guard let thumbnail = await imageFile.makeThumbnail(displayScale: displayScale) else {
                    loadedThumbnail = Image(systemName: "x.square")
                    return
                }
                loadedThumbnail = Image(uiImage: thumbnail)
            }
    }
    
    @MainActor
    @ViewBuilder
    var content: some View {
        if let loadedThumbnail {
            loadedThumbnail
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxHeight: ImageFile.maxThumbnailHeight)
        } else {
            ProgressView()
                .frame(width: ImageFile.maxThumbnailHeight, height: ImageFile.maxThumbnailHeight)
        }
    }
}
