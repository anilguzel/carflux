import CarPlay
import UIKit

/// Araç ekranında TV: kanal listesi (son izlenenler + kategoriler), kanal değiştirme.
extension CarSession {
    func showChannelList() {
        guard let ic = interfaceController else { return }
        let svc = IPTVService.shared
        guard svc.isConfigured else {
            let info = CPListItem(text: "TV hesabı ekli değil", detailText: "Telefonda TV sekmesinden ekle",
                                  image: UIImage(systemName: "tv.slash"))
            ic.pushTemplate(CPListTemplate(title: "TV", sections: [CPListSection(items: [info])]), animated: true, completion: nil)
            return
        }
        if svc.channels.isEmpty {
            Task { @MainActor in
                await svc.load()
                if !svc.channels.isEmpty { self.showChannelList() }
            }
            return
        }

        var sections: [CPListSection] = []
        let recent = svc.recent
        if !recent.isEmpty {
            sections.append(CPListSection(items: recent.prefix(5).map { channelItem($0, list: recent) },
                                          header: "Son izlenenler", sectionIndexTitle: nil))
        }
        let cats: [CPListItem] = svc.categories.map { cat in
            let count = svc.channels(in: cat.id).count
            let li = CPListItem(text: cat.name, detailText: "\(count) kanal", image: UIImage(systemName: "folder"))
            li.accessoryType = .disclosureIndicator
            li.handler = { [weak self] _, done in
                done()
                self?.showChannels(in: cat)
            }
            return li
        }.filter { !($0.detailText ?? "").hasPrefix("0 ") }
        let room = max(0, CPListTemplate.maximumItemCount - sections.reduce(0) { $0 + $1.items.count })
        sections.append(CPListSection(items: Array(cats.prefix(room)), header: "Kategoriler", sectionIndexTitle: nil))
        ic.pushTemplate(CPListTemplate(title: "TV", sections: sections), animated: true, completion: nil)
    }

    private func showChannels(in cat: TVCategory) {
        guard let ic = interfaceController else { return }
        let list = IPTVService.shared.channels(in: cat.id)
        let items = list.prefix(CPListTemplate.maximumItemCount).map { channelItem($0, list: list) }
        ic.pushTemplate(CPListTemplate(title: cat.name, sections: [CPListSection(items: Array(items))]),
                        animated: true, completion: nil)
    }

    func channelItem(_ c: TVChannel, list: [TVChannel]) -> CPListItem {
        let li = CPListItem(text: c.name, detailText: nil, image: UIImage(systemName: "tv"))
        li.isPlaying = TVPlayer.shared.channel == c
        li.handler = { [weak self] _, done in
            done()
            self?.playChannel(c, list: list)
        }
        if let logo = c.logo {
            URLSession.shared.dataTask(with: logo) { data, _, _ in
                guard let data, let img = UIImage(data: data) else { return }
                DispatchQueue.main.async { li.setImage(img) }
            }.resume()
        }
        return li
    }

    func playChannel(_ c: TVChannel, list: [TVChannel]) {
        TVPlayer.shared.play(c, in: list)
        mode = .tv
        interfaceController?.popToRootTemplate(animated: true, completion: nil)
    }

    func channelSearchResults(_ text: String) -> [CPListItem] {
        let found = IPTVService.shared.search(text)
        return found.prefix(CPListTemplate.maximumItemCount).map { c in
            let li = CPListItem(text: c.name, detailText: nil, image: UIImage(systemName: "tv"))
            li.userInfo = c
            return li
        }
    }
}
