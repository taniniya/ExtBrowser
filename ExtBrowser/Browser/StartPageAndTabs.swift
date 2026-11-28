import UIKit

/// スタートページ: 大きなタイトル + お気に入りタイル + プライバシーカード (Brave風シールド要約)
final class StartPageView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onSelectURL: ((URL) -> Void)?
    private let titleLabel = UILabel()
    private let subLabel = UILabel()
    private var collection: UICollectionView!
    private let shieldCard = UIView()
    private let shieldLabel = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .systemBackground
        titleLabel.text = "Start Page"; titleLabel.font = .systemFont(ofSize: 34, weight: .bold)
        subLabel.text = "お気に入り"; subLabel.font = .systemFont(ofSize: 20, weight: .semibold)
        let layout = UICollectionViewFlowLayout()
        layout.itemSize = CGSize(width: 76, height: 96); layout.minimumInteritemSpacing = 8; layout.minimumLineSpacing = 12
        collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.dataSource = self; collection.delegate = self
        collection.backgroundColor = .clear; collection.isScrollEnabled = false
        collection.register(FavoriteCell.self, forCellWithReuseIdentifier: "f")
        shieldCard.backgroundColor = .secondarySystemBackground; shieldCard.layer.cornerRadius = 20
        shieldLabel.font = .systemFont(ofSize: 14); shieldLabel.textColor = .secondaryLabel; shieldLabel.numberOfLines = 0
        for v in [titleLabel, subLabel, shieldCard] { v.translatesAutoresizingMaskIntoConstraints = false; addSubview(v) }
        collection.translatesAutoresizingMaskIntoConstraints = false; addSubview(collection)
        shieldLabel.translatesAutoresizingMaskIntoConstraints = false; shieldCard.addSubview(shieldLabel)
        NSLayoutConstraint.activate([
            titleLabel.topAnchor.constraint(equalTo: topAnchor, constant: 28),
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 30),
            subLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 22),
            collection.topAnchor.constraint(equalTo: subLabel.bottomAnchor, constant: 14),
            collection.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            collection.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            collection.heightAnchor.constraint(equalToConstant: 220),
            shieldCard.topAnchor.constraint(equalTo: collection.bottomAnchor, constant: 10),
            shieldCard.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 18),
            shieldCard.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -18),
            shieldLabel.topAnchor.constraint(equalTo: shieldCard.topAnchor, constant: 16),
            shieldLabel.leadingAnchor.constraint(equalTo: shieldCard.leadingAnchor, constant: 18),
            shieldLabel.trailingAnchor.constraint(equalTo: shieldCard.trailingAnchor, constant: -18),
            shieldLabel.bottomAnchor.constraint(equalTo: shieldCard.bottomAnchor, constant: -16),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func refresh() {
        collection.reloadData()
        let s = AdBlockEngine.shared.stats
        shieldLabel.text = "🛡 シールド\n広告ブロック \(AdBlockEngine.shared.enabled ? "ON" : "OFF") ・ 有効フィルタ \(s.blockedLists) 塊 ・ 拡張機能 \(ExtensionManager.shared.extensions.count) 個"
    }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { DataStore.shared.bookmarks.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: "f", for: ip) as! FavoriteCell
        cell.configure(with: DataStore.shared.bookmarks[ip.row])
        return cell
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) {
        if let u = URL(string: DataStore.shared.bookmarks[ip.row].url) { onSelectURL?(u) }
    }
}
final class FavoriteCell: UICollectionViewCell {
    private let circle = UIView(); private let initial = UILabel(); private let label = UILabel()
    override init(frame: CGRect) {
        super.init(frame: frame)
        circle.layer.cornerRadius = 28; circle.backgroundColor = .secondarySystemBackground
        initial.font = .systemFont(ofSize: 22, weight: .semibold); initial.textAlignment = .center
        label.font = .systemFont(ofSize: 12); label.textAlignment = .center; label.textColor = .label
        for v in [circle, label] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        initial.translatesAutoresizingMaskIntoConstraints = false; circle.addSubview(initial)
        NSLayoutConstraint.activate([
            circle.topAnchor.constraint(equalTo: contentView.topAnchor), circle.centerXAnchor.constraint(equalTo: contentView.centerXAnchor),
            circle.widthAnchor.constraint(equalToConstant: 56), circle.heightAnchor.constraint(equalToConstant: 56),
            initial.centerXAnchor.constraint(equalTo: circle.centerXAnchor), initial.centerYAnchor.constraint(equalTo: circle.centerYAnchor),
            label.topAnchor.constraint(equalTo: circle.bottomAnchor, constant: 6),
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    func configure(with b: Bookmark) { initial.text = String(b.title.prefix(1)); label.text = b.title }
}

/// タブ一覧: スナップショット付きカードグリッド (Safari/Chrome風)
final class TabsOverviewViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let tabs: [BrowserTab]; private let active: Int
    var onSelect: ((Int) -> Void)?; var onClose: ((Int) -> Void)?; var onNew: ((Bool) -> Void)?
    private var collection: UICollectionView!
    init(tabs: [BrowserTab], active: Int) { self.tabs = tabs; self.active = active; super.init(nibName: nil, bundle: nil); title = "タブ" }
    required init?(coder: NSCoder) { fatalError() }
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let layout = UICollectionViewFlowLayout()
        let w = (view.bounds.width - 48) / 2
        layout.itemSize = CGSize(width: w, height: w * 1.35); layout.minimumInteritemSpacing = 16; layout.minimumLineSpacing = 16
        layout.sectionInset = UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.dataSource = self; collection.delegate = self; collection.backgroundColor = .clear
        collection.register(TabCell.self, forCellWithReuseIdentifier: "t")
        view.addSubview(collection)
        navigationItem.leftBarButtonItem = UIBarButtonItem(image: UIImage(systemName: "plus"), style: .plain, target: self, action: #selector(addTab))
        navigationItem.rightBarButtonItems = [
            UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done)),
            UIBarButtonItem(image: UIImage(systemName: "eye.slash"), style: .plain, target: self, action: #selector(addPrivate)),
        ]
    }
    @objc private func done() { dismiss(animated: true) }
    @objc private func addTab() { onNew?(false) }
    @objc private func addPrivate() { onNew?(true) }
    func collectionView(_ cv: UICollectionView, numberOfItemsInSection s: Int) -> Int { tabs.count }
    func collectionView(_ cv: UICollectionView, cellForItemAt ip: IndexPath) -> UICollectionViewCell {
        let cell = cv.dequeueReusableCell(withReuseIdentifier: "t", for: ip) as! TabCell
        cell.configure(with: tabs[ip.row], isActive: ip.row == active)
        cell.onClose = { [weak self] in self?.onClose?(ip.row); self?.dismiss(animated: true) }
        return cell
    }
    func collectionView(_ cv: UICollectionView, didSelectItemAt ip: IndexPath) { onSelect?(ip.row) }
}
final class TabCell: UICollectionViewCell {
    private let imageView = UIImageView(); private let label = UILabel(); private let closeBtn = UIButton()
    var onClose: (() -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        contentView.backgroundColor = .secondarySystemBackground; contentView.layer.cornerRadius = 16; contentView.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill; imageView.clipsToBounds = true
        label.font = .systemFont(ofSize: 12, weight: .medium); label.textAlignment = .center
        closeBtn.setImage(UIImage(systemName: "xmark.circle.fill"), for: .normal); closeBtn.tintColor = .secondaryLabel
        closeBtn.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)
        for v in [imageView, label, closeBtn] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor), imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor), imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.bottomAnchor.constraint(equalTo: label.topAnchor, constant: -6),
            label.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 6), label.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            label.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -8), label.heightAnchor.constraint(equalToConstant: 16),
            closeBtn.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 6), closeBtn.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -6),
            closeBtn.widthAnchor.constraint(equalToConstant: 26), closeBtn.heightAnchor.constraint(equalToConstant: 26),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
    @objc private func closeTapped() { onClose?() }
    func configure(with tab: BrowserTab, isActive: Bool) {
        imageView.image = tab.snapshot
        label.text = (tab.isPrivate ? "🕶 " : "") + tab.displayTitle
        contentView.layer.borderWidth = isActive ? 2 : 0
        contentView.layer.borderColor = UIColor.label.cgColor
    }
}
