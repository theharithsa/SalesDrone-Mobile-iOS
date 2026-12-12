import SwiftUI

struct AccountAvatar: View {
    @EnvironmentObject private var session: AppSession
    var size: CGFloat = 46

    var body: some View {
        AccountAvatarImage(name: session.displayName, photoURL: session.profilePhotoURL, size: size)
    }
}

struct AccountAvatarImage: View {
    let name: String
    let photoURL: URL?
    let size: CGFloat

    var body: some View {
        Group {
            if let url = photoURL {
                AsyncImage(url: url) { phase in
                    if case .success(let image) = phase {
                        image.renderingMode(.original).resizable().scaledToFill()
                    } else {
                        initials
                    }
                }
                .id(url)
            } else {
                initials
            }
        }
        .frame(width: size, height: size)
        .background(.quaternary)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private var initials: some View {
        let letters = name.split(whereSeparator: \.isWhitespace).prefix(2).compactMap(\.first)
        return Text(String(letters).uppercased())
            .font(size < 32 ? .caption.weight(.semibold) : .headline)
            .foregroundStyle(.primary)
    }
}
