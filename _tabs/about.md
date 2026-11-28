---
# the default layout is 'page'
icon: fas fa-info-circle
order: 4
---

## 关于我

我叫刘存之，谱名（在家族谱牒中登记的名字）刘宇泽，网名 exyone。祖籍河北沧州，出生于山东东营，2010 年出生，目前就读高一。课业负担逐年加重，博客更新速度可能下降，敬请理解。我在现实中话不多，在网络交流中发言较多；兴趣较为小众，不涉及大众化的领域。

### 名字的由来

这个名字出自道教典籍。*《道德经》*中有"绵绵若存，用之不勤"，我希望博客也能持续、稳定地延续。葛洪*《抱朴子》*中有"存之则在，忽之则亡"。孟子也说过"庶民去之，君子存之"。孟子属于儒家学者，但上述三处引文都包含"存"字。此外，"之"字在魏晋南北朝的人名中很常见，例如王羲之、祖冲之、刘穆之；这与"之"字在五斗米教中的地位有关。改名的原因是原谱名较为常见，且父母同意。父母的理由是改名可以改善运势。

后来我皈依天主教，这个名字仍然保留，原因是它具有独特性。网名 *exyone* 的来历较为简单：大约在 2021 年，我经常把 *oxygen* 拼错，尝试过几种拼法后，偶然确定了 *exyone*，此后没有再更换。

### 关于这个网站

这个网站没有备案。原因有两点：一是未成年人备案手续较为复杂；二是网站内容涉及宗教元素（声明：本人不支持任何以宗教形式进行的叛乱活动，坚决拥护中国共产党的领导和中国特色社会主义）。如果你介意这些内容，建议不要与本网站交换友链，以免造成不便。

网站的程序经历过多次变更：先后使用 Halo、Jekyll、Eleventy、我自行编写的 Zest，之后再次使用 Halo，并于 2026 年 9 月重新使用 Jekyll + Chirpy。选择这一组合的原因是它成熟、稳定、易于维护：样式由主题提供，我只需管理内容。对于不能经常回家的高中生而言，**稳定和易于维护是首要条件**。我自行开发的 Zest SSG 会继续长期维护。评论系统先后使用过 Twikoo、Giscus、Remark42，目前使用 Waline。图床使用兰空图床，并通过 Cloudflare Tunnel 连接；选择这一方案的目的不是提高访问速度，而是便于控制。

_（2026/09/27更新：站点右下角的徽标形象来源于[manalogues](https://manalogues.com/mana/)）_

## 兴趣爱好

我的兴趣爱好较为小众。软件开发不再赘述，这个网站中已有大量开发笔记。

**写诗**是我的主要爱好。我写诗，并将自己视为诗人，但尚未整理成诗集；词作分散收录在[诗集](/poems/)页面。体裁方面，我写古体诗、格律诗和词。用韵方面，我偏好中华新韵：《平水韵》共一百零六韵，限制较严；新韵按普通话四声划分平仄，门槛较低。词牌方面，我仍依照《词林正韵》。因此，我在形式上倾向复古，在韵律上支持新韵，不归入传统派或激进派。我也写过一篇[格律入门](/posts/chinese-metrical-poetry/)，内容从平仄、韵部、粘对、拗救讲到词与曲，目的是为后来的学习者提供参考。

其余爱好如下。**拍照**：我使用一些非典型设备进行拍摄，包括手表、较早的诺基亚手机和老款 iPhone，目的在于尝试不同设备。大部分照片因一张 TF 卡遗失而丢失（**需要妥善管理存储设备**）。**钢笔**：我曾使用钢笔，并写过一篇[钢笔杂记](/posts/victory-nib-and-fountain-pen-notes/)，最后保留两支胜利尖。**爬宠**：我养过蚂蚁、蜘蛛和守宫。原计划饲养一窝针毛收获蚁，原因是它不需要频繁照料；暑假期间忘记蓄水，导致蚂蚁死亡。这一窝同样未能养活。

### 性格与写诗

我较为感性。日常交往中话不多，外表显得理性，但容易冲动，情绪波动较大，只是较少外露。写诗是我处理情绪的方式：我在高兴或低落时都会写诗，写作之后情绪得到疏解。

## 作为开发者

作为软件开发者，我使用的编程语言有 C#、JavaScript，以及为 Zest SSG 深入学习的 F#。我认为这三种语言已经够用，能够覆盖绝大多数场景。在 AI 时代，语言选择的重要性似乎有所下降，项目架构设计和技术选型更为关键。

[Zest SSG](https://github.com/exyonefs/zest) 是我投入精力最多的项目。它使用 F# 和 C# 混合编写，是一个静态网站生成器，核心主张是：**模板就是真正的代码，而不是字符串**。页面文件 `.zest.fsx` 是 F# 脚本，构建时由 `dotnet fsi` 执行。样式使用我自行编写的 ZCSS，这是一种支持嵌套、`let` 绑定和数学表达式的 CSS 超集。配置只使用 TOML，不使用 YAML。项目目前处于**内测**阶段，以 Apache 2.0 许可开源，欢迎提交 Star 或提出意见。

需要说明：软件开发消耗大量精力。我在出于兴趣开发时动力较足，但我目前做不到将其做成可投入生产的完整项目。因此我公开的开源作品较少。我虽然乐于讨论各种技术栈，但实际技术水平有限；这不是谦辞，而是事实。

## 联系方式

联系方式如下：GitHub 账号 [@exyonefs](https://github.com/exyonefs)；电子邮箱 [admin@exyon.ee](mailto:admin@exyon.ee)。_admin@exyon.ee_ 是使用 **Cloudflare Email** 搭建的域名邮箱，收到的邮件会自动转发至 _exyone.dev@icloud.com_。备用邮箱为 [exyone@qq.com](mailto:exyone@qq.com)。

## 几经波折的域名

域名用于标识网站，是网站的访问入口。我在阿里云购买的第一个域名是 `exyone.me`。当时新用户支付一块钱即可购买限定后缀，我选择了 `.me`。`.me` 在英语中意为"我"，适合用作个人博客域名。由于每年续费需要 130 元，我放弃了这一域名。`.com` 后缀的续费为每年 80 元，在可接受范围内，但 `exyone.com` 已于 2021 年被一个组织注册，最近一次续费延续至 2027 年。该域名长期闲置，但仍在续费。

我也考虑过拆分网名。`exy.one` 由美国注册商 **Porkbun** 持有，挂牌价为 20 万。`exyo.ne` 是尼日尔的国别域名，每年续费 2000 元。退而求其次，我考虑 `exyo.net`，其续费价格为每年 100 多，与 `.me` 相近。

我在[索玛](https://suo.ma)的博客里找到了合适的域名方案：欧洲国家爱沙尼亚的 `.ee` 在[趣域网](https://quyu.net)上每年费用为 88 元。我购买了 `exyon.ee`，并续费至 2031 年。后来发现 [SpaceShip](https://www.spaceship.com) 上的 `.top` 每年费用为十块，于是购买 `exyone.top`，用于 **GitHub Pages** 并兼作镜像（注：GitHub Pages 已换回初始的 exyonefs.github.io，该 `.top` 域名现用于其他用途）。

_以上为当前版本，后续可能继续补充。_

> 欢迎访问这个网站。可以阅读文章、发表评论，也可以直接留言。我愿意与你交流。
{: .prompt-tip }

---

## 题客栈

**莫道蓬门小，清幽胜琼楼。**

**一隅藏天地，流水遇知音。**

<div style="text-align: right;"><em><small>甲辰年冬月十五作此诗</small></em></div>

<details>
  <summary style="cursor: pointer; color: #666; font-size: 0.9em; margin-top: 1em;">
    <strong>英文译文 / English Translation</strong>
  </summary>
  <div>
    <h4>Inscribed at the Inn</h4>
    <p><strong>Don't say the thatched gate is humble and small, Its quiet seclusion outshines the jade towers tall.</strong></p>
    <p><strong>In this humble corner, heaven and earth hide, By the flowing stream, a kindred soul I find.</strong></p>
    <div style="text-align: right;"><em><small>Written on the Fifteenth Day of the Eleventh Moon, in the Jia-Chen Year of the Wood Dragon</small></em></div>
  </div>
</details>
