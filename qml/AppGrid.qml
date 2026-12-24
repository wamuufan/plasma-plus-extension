import QtQuick
import org.kde.kirigami as Kirigami

// Paginated App Grid: paging, reordering and folder drag-and-drop.
Item {
    id: appGridStage

    // Scene context
    required property var container
    readonly property var controller: container.controller
    required property var primaryLayer
    readonly property Item gridRoot: appGridStage
    property alias appPages: appPages
    property alias folderTitleInput: folderPopupOverlay.folderTitleInput
    readonly property Item folderPopup: folderPopupOverlay.folderPopup
    readonly property Item folderPagesList: folderPopupOverlay.folderPagesList
    readonly property Item folderScrollView: folderPopupOverlay.folderScrollView
    readonly property Item folderPointerArea: folderPopupOverlay.folderPointerArea

    anchors.left: parent.left
    anchors.right: parent.right
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    anchors.topMargin: primaryLayer.appsStageTop
    anchors.bottomMargin: primaryLayer.appsStageBottom
    anchors.leftMargin: primaryLayer.appsStageLeft
    anchors.rightMargin: primaryLayer.appsStageRight
    z: 12

    readonly property real labelScale: container.opt.AppLabelScalePct / 100.0
    readonly property int effectiveDotsPos: container.pageDotsPosition === 0
                                            ? (container.isVerticalAppGrid ? 4 : 1)
                                            : container.pageDotsPosition
    property real openFolderOriginX: width / 2
    property real openFolderOriginY: height / 2

    readonly property bool hasFolderApi: controller.appsModel.pageCount !== undefined
    readonly property bool isFreePlacement: hasFolderApi && container.appGridFreePlacement && (controller.appsModel.freePlacement === undefined ? true : controller.appsModel.freePlacement)
    readonly property int layoutRev: hasFolderApi ? controller.appsModel.layoutRevision : 0
    readonly property int itemsPerPage: container.gridCols * container.gridRows
    readonly property int basePageCount: hasFolderApi
                                         ? (layoutRev >= 0 ? controller.appsModel.pageCount : 1)
                                         : Math.max(1, Math.ceil(controller.appsModel.count / itemsPerPage))
    readonly property int pageCount: (draggingGridPage >= 0 && hasFolderApi) ? (basePageCount + 1) : basePageCount
    onPageCountChanged: {
        appPages.syncPagesModel()
    }

    property string openFolderId: ""
    property bool pendingFocusFolderTitle: false
    readonly property bool effectFolderOpen: controller.folderOpen === true
    onEffectFolderOpenChanged: {
        if (!effectFolderOpen && openFolderId !== "") {
            commitFolderTitle()
            openFolderId = ""
        }
    }
    readonly property bool closeFolderTrigger: !controller.appsMode || container.searching || (controller.overviewActive === false) || !container.foldersEnabled
    onCloseFolderTriggerChanged: {
        if (closeFolderTrigger) {
            closeContextMenu()
            if (openFolderId !== "") {
                commitFolderTitle()
                openFolderId = ""
            }
        }
    }
    onOpenFolderIdChanged: {
        if (controller.folderOpen !== undefined) {
            controller.folderOpen = (openFolderId !== "")
        }
        if (openFolderId !== "") {
            closeContextMenu()
        } else {
            pendingFocusFolderTitle = false
            folderDragIndex = -1
            folderDragOutside = false
            folderDragApp = ({})
            folderHoveredIndex = -1
            folderHoveredRemoveBtn = false
            folderEdgeDir = 0
            folderEdgePageTimer.stop()
            folderPagesList.currentIndex = 0
            if (!container.searching) {
                container.forceActiveFocus()
            }
        }
    }
    readonly property var openFolderApps: (openFolderId !== "" && hasFolderApi && layoutRev >= 0)
                                          ? controller.appsModel.getFolderApps(openFolderId)
                                          : []
    onOpenFolderAppsChanged: {
        if (openFolderId !== "" && openFolderApps.length === 0) {
            openFolderId = ""
        }
    }
    readonly property string openFolderName: {
        if (openFolderId === "" || !hasFolderApi) {
            return ""
        }
        const rev = layoutRev
        if (rev < 0) {
            return "Folder"
        }
        const pCount = controller.appsModel.pageCount
        for (let p = 0; p < pCount; ++p) {
            const n = controller.appsModel.pageItemCount(p)
            for (let s = 0; s < n; ++s) {
                const item = controller.appsModel.getPageItem(p, s)
                if (item && item.isFolder && item.id === openFolderId) {
                    return item.name || "Folder"
                }
            }
        }
        return "Folder"
    }

    function commitFolderTitle() {
        if (openFolderId !== "" && hasFolderApi) {
            const t = folderTitleInput.text.trim()
            if (t.length > 0 && t !== openFolderName) {
                controller.appsModel.renameFolder(openFolderId, t)
            }
        }
    }

    // App Grid right-click context menu state
    property bool contextMenuOpen: false
    property real contextMenuX: 0
    property real contextMenuY: 0
    property int contextMenuPage: -1
    property int contextMenuSlot: -1
    property var contextMenuTarget: ({})
    property var contextMenuItems: []

    function closeContextMenu() {
        contextMenuOpen = false
        contextMenuItems = []
    }

    function openContextMenuAt(stageX, stageY, hit) {
        if (draggingGridPage >= 0 || container.searching || openFolderId !== "") {
            return
        }
        const items = []
        let targetEntry = ({})
        const targetPage = hit ? hit.page : appPages.currentIndex
        const occupied = Boolean(hit && hit.inBounds && hit.occupied)
        if (occupied) {
            targetEntry = itemAtPageSlot(hit.page, hit.slot)
            if (targetEntry.isFolder === true) {
                if (container.foldersEnabled) {
                    items.push({ action: "openFolder", label: "Open folder", icon: "document-open" })
                    items.push({ action: "renameFolder", label: "Rename folder", icon: "edit-rename" })
                }
                items.push({ action: "dissolveFolder", label: "Ungroup folder", icon: "edit-delete-remove" })
            } else if (container.foldersEnabled && hasFolderApi) {
                items.push({ action: "createFolder", label: "Create folder", icon: "folder-new" })
                const folders = controller.appsModel.listFolders ? controller.appsModel.listFolders() : []
                for (let i = 0; i < folders.length; ++i) {
                    const f = folders[i]
                    if (f && f.id) {
                        items.push({
                            action: "addToFolder",
                            folderId: f.id,
                            label: "Add to \"" + (f.name || "Folder") + "\"",
                            icon: "folder"
                        })
                    }
                }
            }
        }
        if (container.showSortPageContextMenu && hasFolderApi) {
            if (items.length > 0) {
                items.push({ isSeparator: true })
            }
            items.push({ action: "sortPage", label: "Sort this page (A–Z)", icon: "view-sort-ascending" })
        }
        if (items.length === 0) {
            closeContextMenu()
            return
        }
        contextMenuPage = targetPage
        contextMenuSlot = occupied ? hit.slot : -1
        contextMenuTarget = occupied ? targetEntry : ({})
        contextMenuItems = items
        contextMenuX = stageX
        contextMenuY = stageY
        contextMenuOpen = true
    }

    function focusFolderTitleAfterOpen() {
        if (folderPopupOverlay.visible) {
            pendingFocusFolderTitle = false
            Qt.callLater(function() {
                folderTitleInput.forceActiveFocus()
                folderTitleInput.selectAll()
            })
        } else {
            pendingFocusFolderTitle = true
        }
    }

    function executeContextMenuAction(item) {
        if (!item || !hasFolderApi) {
            closeContextMenu()
            return
        }
        const p = contextMenuPage
        const s = contextMenuSlot
        const target = contextMenuTarget
        const action = item.action || ""
        closeContextMenu()

        if (action === "createFolder") {
            if (p >= 0 && s >= 0 && controller.appsModel.createFolderWithApp) {
                const fid = controller.appsModel.createFolderWithApp(p, s, "Folder")
                if (fid && fid !== "") {
                    const g = gridGeometry()
                    const col = s % g.cols
                    const row = Math.floor(s / g.cols)
                    openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                    openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                    openFolderId = fid
                    focusFolderTitleAfterOpen()
                }
            }
        } else if (action === "addToFolder") {
            if (p >= 0 && s >= 0 && item.folderId && controller.appsModel.addAppToFolder) {
                controller.appsModel.addAppToFolder(p, s, item.folderId)
            }
        } else if (action === "openFolder") {
            if (target && target.id) {
                const g = gridGeometry()
                const col = s >= 0 ? (s % g.cols) : 0
                const row = s >= 0 ? Math.floor(s / g.cols) : 0
                openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                openFolderId = target.id || ""
            }
        } else if (action === "renameFolder") {
            if (target && target.id) {
                const g = gridGeometry()
                const col = s >= 0 ? (s % g.cols) : 0
                const row = s >= 0 ? Math.floor(s / g.cols) : 0
                openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                openFolderId = target.id || ""
                focusFolderTitleAfterOpen()
            }
        } else if (action === "dissolveFolder") {
            if (target && target.id && controller.appsModel.dissolveFolder) {
                controller.appsModel.dissolveFolder(target.id || "")
            }
        } else if (action === "sortPage") {
            if (p >= 0 && controller.appsModel.sortPage) {
                controller.appsModel.sortPage(p)
            }
        }
    }

    // Grid hover + live-swap drag-and-drop state
    property int hoveredGridPage: -1
    property int hoveredGridSlot: -1
    property int draggingGridPage: -1
    property int draggingGridSlot: -1
    property var draggingItemData: ({})
    property real dragX: 0
    property real dragY: 0
    property int hoverGridPage: -1
    property int hoverGridSlot: -1
    property bool hoverIsMerge: false
    property int pendingEdgeDir: 0

    // Folder popup hover + live-swap drag-and-drop state
    property int folderHoveredIndex: -1
    property bool folderHoveredRemoveBtn: false
    property int folderDragIndex: -1
    property var folderDragApp: ({})
    property real folderDragX: 0
    property real folderDragY: 0
    property bool folderDragOutside: false
    property int folderEdgeDir: 0
    property real folderWheelAccum: 0

    Timer {
        id: swapCooldownTimer
        interval: 75
        repeat: false
    }

    Timer {
        id: reorderDwellTimer
        interval: 140
        repeat: false
        property int pendingSwapPage: -1
        property int pendingSwapSlot: -1
        onTriggered: {
            if (!appGridStage.isFreePlacement
                    && appGridStage.hasFolderApi
                    && appGridStage.draggingGridPage >= 0
                    && !appGridStage.hoverIsMerge
                    && pendingSwapPage >= 0
                    && pendingSwapSlot >= 0
                    && (pendingSwapPage !== appGridStage.draggingGridPage || pendingSwapSlot !== appGridStage.draggingGridSlot)
                    && !swapCooldownTimer.running) {
                const res = controller.appsModel.movePageItem(appGridStage.draggingGridPage, appGridStage.draggingGridSlot, pendingSwapPage, pendingSwapSlot)
                if (res && res.page !== undefined) {
                    appGridStage.draggingGridPage = res.page
                    appGridStage.draggingGridSlot = res.slot
                    swapCooldownTimer.restart()
                }
            }
        }
    }

    function resetReorderDwell() {
        reorderDwellTimer.stop()
        reorderDwellTimer.pendingSwapPage = -1
        reorderDwellTimer.pendingSwapSlot = -1
    }

    function gridGeometryFor(availW, availH) {
        const cols = container.gridCols
        const rows = container.gridRows
        const gridW = Math.max(cols * 48, Math.floor(availW * container.appGridWidthFraction))
        const gridH = Math.max(rows * 48, Math.floor(availH * container.appGridHeightFraction))
        const cellW = Math.max(1, Math.floor(gridW / cols))
        const cellH = Math.max(1, Math.floor(gridH / rows))
        const actualW = cellW * cols
        const actualH = cellH * rows
        let gridX = (availW - actualW) / 2
        if (container.appGridHAlignment === 1) {
            gridX = 0
        } else if (container.appGridHAlignment === 2) {
            gridX = availW - actualW
        }
        let gridY = (availH - actualH) / 2
        if (container.appGridVAlignment === 1) {
            gridY = 0
        } else if (container.appGridVAlignment === 2) {
            gridY = availH - actualH
        }
        return { cols: cols, rows: rows, cellW: cellW, cellH: cellH, actualW: actualW, actualH: actualH, gridX: gridX, gridY: gridY }
    }

    function gridGeometry() {
        return gridGeometryFor(appPages.width, appPages.height)
    }

    function itemCountOnPage(p) {
        if (hasFolderApi) {
            return layoutRev >= 0 ? controller.appsModel.pageItemCount(p) : 0
        }
        return Math.max(0, Math.min(itemsPerPage, controller.appsModel.count - p * itemsPerPage))
    }

    function itemAtPageSlot(p, s) {
        if (hasFolderApi) {
            return (layoutRev >= 0 ? controller.appsModel.getPageItem(p, s) : ({})) || ({})
        }
        return controller.appsModel.get(p * itemsPerPage + s) || ({})
    }

    function gridSlotAtLocal(mx, my) {
        const g = gridGeometry()
        const lx = mx - g.gridX
        const ly = my - g.gridY
        const col = Math.floor(lx / g.cellW)
        const row = Math.floor(ly / g.cellH)
        const curPage = appPages.currentIndex
        const countOnPage = itemCountOnPage(curPage)
        if (col < 0 || col >= g.cols || row < 0 || row >= g.rows) {
            return { page: curPage, slot: -1, rawSlot: -1, inBounds: false, occupied: false, countOnPage: countOnPage, normX: 0.5, normY: 0.5 }
        }
        const localIdx = row * g.cols + col
        const normX = (lx - col * g.cellW) / g.cellW
        const normY = (ly - row * g.cellH) / g.cellH
        if (isFreePlacement) {
            const entry = itemAtPageSlot(curPage, localIdx)
            const occupied = Boolean(entry && entry.isEmpty !== true && (entry.isFolder === true || (entry.id !== undefined && entry.id !== "")))
            return {
                page: curPage,
                slot: occupied ? localIdx : -1,
                rawSlot: localIdx,
                inBounds: true,
                occupied: occupied,
                countOnPage: countOnPage,
                normX: normX,
                normY: normY,
            }
        }
        const occupied = localIdx < countOnPage
        return {
            page: curPage,
            slot: occupied ? localIdx : -1,
            rawSlot: localIdx,
            inBounds: true,
            occupied: occupied,
            countOnPage: countOnPage,
            normX: normX,
            normY: normY,
        }
    }

    function startGridDrag(page, slot, itemData, px, py) {
        closeContextMenu()
        resetReorderDwell()
        const startPage = (page >= 0) ? page : Math.max(0, appPages.currentIndex)
        draggingGridPage = page
        draggingGridSlot = slot
        draggingItemData = itemData || ({})
        if (appPages.currentIndex !== startPage && startPage < appPagesModel.count) {
            appPages.currentIndex = startPage
        }
        updateGridDrag(px, py)
    }

    function updateGridDrag(px, py) {
        dragX = px
        dragY = py

        const hit = gridSlotAtLocal(px - appPages.x, py - appPages.y)
        const curPage = hit.page
        if (isFreePlacement) {
            resetReorderDwell()
            if (hit.inBounds) {
                if (hit.occupied && hit.slot >= 0) {
                    const targetSlot = hit.slot
                    const isSelf = (curPage === draggingGridPage && targetSlot === draggingGridSlot)
                    if (isSelf) {
                        hoverGridPage = -1
                        hoverGridSlot = -1
                        hoverIsMerge = false
                    } else if (!draggingItemData.isFolder && container.dragFolderMergeEnabled) {
                        hoverGridPage = curPage
                        hoverGridSlot = targetSlot
                        hoverIsMerge = true
                    } else {
                        hoverGridPage = curPage
                        hoverGridSlot = targetSlot
                        hoverIsMerge = false
                    }
                } else if (hit.rawSlot >= 0) {
                    hoverGridPage = curPage
                    hoverGridSlot = hit.rawSlot
                    hoverIsMerge = false
                } else {
                    hoverGridPage = -1
                    hoverGridSlot = -1
                    hoverIsMerge = false
                }
            } else {
                hoverGridPage = -1
                hoverGridSlot = -1
                hoverIsMerge = false
            }
        } else {
            if (hit.inBounds) {
                if (hit.slot >= 0) {
                    const targetSlot = hit.slot
                    const isSelf = (curPage === draggingGridPage && targetSlot === draggingGridSlot)
                    if (isSelf) {
                        resetReorderDwell()
                        hoverIsMerge = false
                        hoverGridPage = -1
                        hoverGridSlot = -1
                    } else if (!draggingItemData.isFolder && container.dragFolderMergeEnabled) {
                        const inCenterBox = (hit.normX >= 0.18 && hit.normX <= 0.82 && hit.normY >= 0.18 && hit.normY <= 0.82)
                        if (inCenterBox) {
                            resetReorderDwell()
                            hoverGridPage = curPage
                            hoverGridSlot = targetSlot
                            hoverIsMerge = true
                        } else {
                            hoverIsMerge = false
                            hoverGridPage = curPage
                            hoverGridSlot = targetSlot
                            if (reorderDwellTimer.pendingSwapPage !== curPage || reorderDwellTimer.pendingSwapSlot !== targetSlot) {
                                reorderDwellTimer.pendingSwapPage = curPage
                                reorderDwellTimer.pendingSwapSlot = targetSlot
                                reorderDwellTimer.restart()
                            }
                        }
                    } else {
                        resetReorderDwell()
                        hoverIsMerge = false
                        hoverGridPage = curPage
                        hoverGridSlot = targetSlot
                        if (!swapCooldownTimer.running) {
                            const res = controller.appsModel.movePageItem(draggingGridPage, draggingGridSlot, curPage, targetSlot)
                            if (res && res.page !== undefined) {
                                draggingGridPage = res.page
                                draggingGridSlot = res.slot
                                swapCooldownTimer.restart()
                            }
                        }
                    }
                } else {
                    resetReorderDwell()
                    hoverIsMerge = false
                    const destSlot = (curPage === draggingGridPage) ? Math.max(0, hit.countOnPage - 1) : hit.countOnPage
                    hoverGridPage = curPage
                    hoverGridSlot = destSlot
                    if ((curPage !== draggingGridPage || destSlot !== draggingGridSlot) && !swapCooldownTimer.running) {
                        const res = controller.appsModel.movePageItem(draggingGridPage, draggingGridSlot, curPage, destSlot)
                        if (res && res.page !== undefined) {
                            draggingGridPage = res.page
                            draggingGridSlot = res.slot
                            appPages.currentIndex = res.page
                            swapCooldownTimer.restart()
                        }
                    }
                }
            } else {
                resetReorderDwell()
                hoverGridPage = -1
                hoverGridSlot = -1
                hoverIsMerge = false
            }
        }

        const edgeMargin = Kirigami.Units.gridUnit * 3
        let edgeDir = 0
        if (!container.isVerticalAppGrid) {
            if (px <= edgeMargin && appPages.currentIndex > 0) {
                edgeDir = -1
            } else if (px >= appGridStage.width - edgeMargin && appPages.currentIndex < pageCount - 1) {
                edgeDir = 1
            }
        } else {
            if (py <= edgeMargin && appPages.currentIndex > 0) {
                edgeDir = -1
            } else if (py >= appGridStage.height - edgeMargin && appPages.currentIndex < pageCount - 1) {
                edgeDir = 1
            }
        }
        pendingEdgeDir = edgeDir
        if (edgeDir !== 0) {
            if (!edgePageTimer.running) {
                edgePageTimer.start()
            }
        } else {
            edgePageTimer.stop()
        }
    }

    function finishGridDrag() {
        edgePageTimer.stop()
        resetReorderDwell()
        const srcP = draggingGridPage
        const srcS = draggingGridSlot
        const dstP = hoverGridPage
        const dstS = hoverGridSlot
        const doMerge = hoverIsMerge
        const dropPage = Math.max(0, appPages.currentIndex)
        const preDropBaseCount = basePageCount

        if (!hasFolderApi || srcP < 0 || srcS < 0) {
            draggingGridPage = -1
            draggingGridSlot = -1
            hoverGridPage = -1
            hoverGridSlot = -1
            hoverIsMerge = false
            draggingItemData = ({})
            pendingEdgeDir = 0
            return
        }

        let desiredPage = dropPage

        if (doMerge && container.dragFolderMergeEnabled && dstP >= 0 && dstS >= 0 && (srcP !== dstP || srcS !== dstS)) {
            controller.appsModel.dropOntoPageItem(srcP, srcS, dstP, dstS)
            const postCount = Math.max(1, controller.appsModel.pageCount)
            const removedPages = preDropBaseCount - postCount
            let mergedPage = dstP
            if (removedPages > 0 && srcP < dstP) {
                mergedPage = Math.max(0, dstP - removedPages)
            }
            desiredPage = Math.min(mergedPage, postCount - 1)
        } else if (isFreePlacement) {
            if (dstP >= 0 && dstS >= 0 && (srcP !== dstP || srcS !== dstS)) {
                const res = controller.appsModel.movePageItem(srcP, srcS, dstP, dstS)
                if (res && res.page !== undefined) {
                    desiredPage = res.page
                }
            } else if (dropPage !== srcP && dropPage >= preDropBaseCount) {
                const res = controller.appsModel.movePageItem(srcP, srcS, dropPage, 0)
                if (res && res.page !== undefined) {
                    desiredPage = res.page
                }
            } else {
                controller.appsModel.compactEmptyPages()
            }
        } else {
            if (dropPage !== srcP && dropPage >= preDropBaseCount) {
                const res = controller.appsModel.movePageItem(srcP, srcS, dropPage, itemCountOnPage(dropPage))
                if (res && res.page !== undefined) {
                    desiredPage = res.page
                }
            }
            controller.appsModel.compactEmptyPages()
        }

        draggingGridPage = -1
        draggingGridSlot = -1
        hoverGridPage = -1
        hoverGridSlot = -1
        hoverIsMerge = false
        draggingItemData = ({})
        pendingEdgeDir = 0

        const finalPageCount = Math.max(1, controller.appsModel.pageCount)
        const clampedTarget = Math.max(0, Math.min(desiredPage, finalPageCount - 1))
        if (appPages.currentIndex !== clampedTarget) {
            appPages.currentIndex = clampedTarget
        }
    }

    function cancelGridDrag() {
        edgePageTimer.stop()
        resetReorderDwell()
        const keepPage = Math.max(0, appPages.currentIndex)
        draggingGridPage = -1
        draggingGridSlot = -1
        hoverGridPage = -1
        hoverGridSlot = -1
        hoverIsMerge = false
        draggingItemData = ({})
        pendingEdgeDir = 0
        if (hasFolderApi) {
            controller.appsModel.compactEmptyPages()
        }
        const clamped = Math.min(keepPage, Math.max(0, basePageCount - 1))
        if (appPages.currentIndex !== clamped) {
            appPages.currentIndex = clamped
        }
    }

    function folderHitAt(mx, my) {
        if (container.folderViewMode === 0) {
            const gridX = (folderPagesList.width - folderPopup.folderCols * folderPopup.cellW) / 2
            const gridY = (folderPagesList.height - folderPopup.folderRows * folderPopup.cellH) / 2
            const col = Math.floor((mx - gridX) / folderPopup.cellW)
            const row = Math.floor((my - gridY) / folderPopup.cellH)
            if (col < 0 || col >= folderPopup.folderCols || row < 0 || row >= folderPopup.folderRows) {
                return null
            }
            const idx = folderPagesList.currentIndex * folderPopup.itemsPerFolderPage + row * folderPopup.folderCols + col
            if (idx < 0 || idx >= openFolderApps.length) {
                return null
            }
            return { idx: idx, cellX: gridX + col * folderPopup.cellW, cellY: gridY + row * folderPopup.cellH }
        }
        const gridX = (folderScrollView.width - folderPopup.folderCols * folderPopup.cellW) / 2
        const ly = my + folderScrollView.contentY
        const col = Math.floor((mx - gridX) / folderPopup.cellW)
        const row = Math.floor(ly / folderPopup.cellH)
        if (col < 0 || col >= folderPopup.folderCols || row < 0) {
            return null
        }
        const idx = row * folderPopup.folderCols + col
        if (idx < 0 || idx >= openFolderApps.length) {
            return null
        }
        return { idx: idx, cellX: gridX + col * folderPopup.cellW, cellY: row * folderPopup.cellH - folderScrollView.contentY }
    }

    function isInsideFolderRemoveCorner(hit, mx, my) {
        if (!hit) {
            return false
        }
        const btnSize = Kirigami.Units.iconSizes.smallMedium + Kirigami.Units.smallSpacing * 2
        return mx >= hit.cellX + folderPopup.cellW - btnSize
               && mx <= hit.cellX + folderPopup.cellW
               && my >= hit.cellY
               && my <= hit.cellY + btnSize
    }

    function startFolderDrag(index, appData, stageX, stageY, localX, localY) {
        folderDragIndex = index
        folderDragApp = appData || ({})
        updateFolderDrag(stageX, stageY, localX, localY)
    }

    function updateFolderDrag(stageX, stageY, localX, localY) {
        folderDragX = stageX
        folderDragY = stageY

        const inPopup = (stageX >= folderPopup.x && stageX <= folderPopup.x + folderPopup.width
                         && stageY >= folderPopup.y && stageY <= folderPopup.y + folderPopup.height)
        folderDragOutside = !inPopup
        if (!inPopup) {
            folderEdgeDir = 0
            folderEdgePageTimer.stop()
            return
        }

        if (container.folderViewMode === 0 && folderPopup.folderPageCount > 1) {
            const edgeMargin = Kirigami.Units.gridUnit * 2.2
            let eDir = 0
            if (!container.isVerticalAppGrid) {
                if (localX <= edgeMargin && folderPagesList.currentIndex > 0) {
                    eDir = -1
                } else if (localX >= folderPointerArea.width - edgeMargin && folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                    eDir = 1
                }
            } else {
                if (localY <= edgeMargin && folderPagesList.currentIndex > 0) {
                    eDir = -1
                } else if (localY >= folderPointerArea.height - edgeMargin && folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                    eDir = 1
                }
            }
            folderEdgeDir = eDir
            if (eDir !== 0) {
                if (!folderEdgePageTimer.running) {
                    folderEdgePageTimer.start()
                }
            } else {
                folderEdgePageTimer.stop()
            }
        } else {
            folderEdgeDir = 0
            folderEdgePageTimer.stop()
        }

        const hit = folderHitAt(localX, localY)
        if (hit && hit.idx !== folderDragIndex && !swapCooldownTimer.running && hasFolderApi && openFolderId !== "") {
            controller.appsModel.moveFolderApp(openFolderId, folderDragIndex, hit.idx)
            folderDragIndex = hit.idx
            swapCooldownTimer.restart()
        }
    }

    function finishFolderDrag() {
        folderEdgePageTimer.stop()
        folderEdgeDir = 0
        const src = folderDragIndex
        const outside = folderDragOutside
        const appId = folderDragApp.id || ""
        const fid = openFolderId

        folderDragIndex = -1
        folderDragOutside = false
        folderDragApp = ({})

        if (!hasFolderApi || fid === "" || src < 0) {
            return
        }
        if (outside && appId !== "") {
            controller.appsModel.removeAppFromFolder(fid, appId, appPages.currentIndex)
        }
    }

    function cancelFolderDrag() {
        folderEdgePageTimer.stop()
        folderEdgeDir = 0
        folderDragIndex = -1
        folderDragOutside = false
        folderDragApp = ({})
    }

    function handleFolderWheel(event) {
        event.accepted = true
        if (folderWheelCooldown.running || container.folderViewMode !== 0 || folderPopup.folderPageCount <= 1) {
            return
        }
        const dx = event.angleDelta.x !== 0 ? event.angleDelta.x : event.pixelDelta.x
        const dy = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
        const isDiscreteVerticalWheel = (event.pixelDelta.x === 0
                                         && event.pixelDelta.y === 0
                                         && event.angleDelta.x === 0
                                         && (Math.abs(event.angleDelta.y) % 120 === 0 || (event.modifiers & Qt.AltModifier)))
        let delta = 0
        if (container.useVerticalAppGridScroll) {
            if (Math.abs(dx) > Math.abs(dy) * 1.5) {
                return
            }
            delta = dy
        } else {
            if (dx !== 0 && Math.abs(dx) >= Math.abs(dy)) {
                delta = dx
            } else if (dx === 0 && isDiscreteVerticalWheel) {
                delta = dy
            } else {
                return
            }
        }
        if (delta === 0) {
            return
        }
        folderWheelAccum += delta
        folderWheelResetTimer.restart()
        if (folderWheelAccum <= -35) {
            folderWheelAccum = 0
            if (folderPagesList.currentIndex < folderPopup.folderPageCount - 1) {
                folderPagesList.currentIndex += 1
                folderWheelCooldown.restart()
            }
        } else if (folderWheelAccum >= 35) {
            folderWheelAccum = 0
            if (folderPagesList.currentIndex > 0) {
                folderPagesList.currentIndex -= 1
                folderWheelCooldown.restart()
            }
        }
    }

    Timer {
        id: folderWheelCooldown
        interval: 240
        repeat: false
    }

    Timer {
        id: folderWheelResetTimer
        interval: 160
        repeat: false
        onTriggered: appGridStage.folderWheelAccum = 0
    }

    Timer {
        id: folderEdgePageTimer
        interval: container.opt.DragPageDelayMs
        repeat: true
        onTriggered: {
            if (appGridStage.folderDragIndex < 0 || appGridStage.folderEdgeDir === 0) {
                stop()
                return
            }
            const nextPage = folderPagesList.currentIndex + appGridStage.folderEdgeDir
            if (nextPage >= 0 && nextPage < folderPopup.folderPageCount) {
                folderPagesList.currentIndex = nextPage
            } else {
                stop()
            }
        }
    }

    Timer {
        id: edgePageTimer
        interval: container.opt.DragPageDelayMs
        repeat: true
        onTriggered: {
            if (appGridStage.draggingGridPage < 0 || appGridStage.pendingEdgeDir === 0) {
                stop()
                return
            }
            const nextPage = appPages.currentIndex + appGridStage.pendingEdgeDir
            if (nextPage >= 0 && nextPage < appGridStage.pageCount) {
                appPages.currentIndex = nextPage
                appGridStage.updateGridDrag(appGridStage.dragX, appGridStage.dragY)
            } else {
                stop()
            }
        }
    }

    readonly property real reveal: container.appGridReveal
    transformOrigin: Item.Bottom
    scale: 0.90 + (0.10 * reveal)
    opacity: container.searching ? 0.0 : (reveal < 0.005 ? 0.0 : reveal)
    visible: !container.searching && (reveal > 0.004 || controller.appsMode || (controller.appsGestureInProgress === true))

    transform: Translate {
        y: (1.0 - appGridStage.reveal) * Kirigami.Units.gridUnit * 5.5
    }

    property real wheelAccum: 0

    function handleAppGridWheel(event) {
        event.accepted = true
        if (wheelCooldown.running) {
            return
        }
        // MouseArea.onWheel delivers complete 2D angleDelta/pixelDelta for touchpad & mouse
        const dx = event.angleDelta.x !== 0 ? event.angleDelta.x : event.pixelDelta.x
        const dy = event.angleDelta.y !== 0 ? event.angleDelta.y : event.pixelDelta.y
        const isDiscreteVerticalWheel = (event.pixelDelta.x === 0
                                         && event.pixelDelta.y === 0
                                         && event.angleDelta.x === 0
                                         && (Math.abs(event.angleDelta.y) % 120 === 0 || (event.modifiers & Qt.AltModifier)))
        let delta = 0
        if (container.useVerticalAppGridScroll) {
            if (Math.abs(dx) > Math.abs(dy) * 1.5) {
                return
            }
            delta = dy
        } else {
            if (dx !== 0 && Math.abs(dx) >= Math.abs(dy)) {
                delta = dx
            } else if (dx === 0 && isDiscreteVerticalWheel) {
                delta = dy
            } else {
                return
            }
        }
        if (delta === 0) {
            return
        }
        wheelAccum += container.opt.InvertAppGridWheel ? -delta : delta
        wheelResetTimer.restart()

        if (wheelAccum <= -35) {
            wheelAccum = 0
            if (appPages.currentIndex < appGridStage.pageCount - 1) {
                appPages.currentIndex += 1
                wheelCooldown.restart()
            }
        } else if (wheelAccum >= 35) {
            wheelAccum = 0
            if (appPages.currentIndex > 0) {
                appPages.currentIndex -= 1
                wheelCooldown.restart()
            }
        }
    }

    Timer {
        id: wheelCooldown
        interval: 260
        repeat: false
    }

    Timer {
        id: wheelResetTimer
        interval: 160
        repeat: false
        onTriggered: appGridStage.wheelAccum = 0
    }

    // Background MouseArea captures full 2D touchpad wheel events while letting clicks pass through
    MouseArea {
        id: appGridWheelArea
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        enabled: appGridStage.visible && !container.searching && appGridStage.openFolderId === ""
        onWheel: function(wheel) {
            appGridStage.handleAppGridWheel(wheel)
        }
    }

    ListModel {
        id: appPagesModel
    }

    ListView {
        id: appPages
        anchors.fill: parent
        anchors.topMargin: (appGridStage.effectiveDotsPos === 2 && pageDots.visible)
                           ? pageDots.height + Kirigami.Units.largeSpacing
                           : 0
        anchors.bottomMargin: (appGridStage.effectiveDotsPos === 1 && pageDots.visible)
                              ? pageDots.height + Kirigami.Units.largeSpacing
                              : 0
        anchors.leftMargin: (appGridStage.effectiveDotsPos === 3 && pageDots.visible)
                            ? pageDots.width + Kirigami.Units.largeSpacing
                            : 0
        anchors.rightMargin: (appGridStage.effectiveDotsPos === 4 && pageDots.visible)
                             ? pageDots.width + Kirigami.Units.largeSpacing
                             : 0
        orientation: container.isVerticalAppGrid ? ListView.Vertical : ListView.Horizontal
        interactive: false
        snapMode: ListView.SnapOneItem
        highlightRangeMode: ListView.StrictlyEnforceRange
        highlightMoveDuration: container.mainDuration
        boundsBehavior: Flickable.StopAtBounds
        clip: true
        onCurrentIndexChanged: {
            appGridStage.closeContextMenu()
            if (pageRestored) {
                controller.lastAppGridPage = Math.max(0, currentIndex)
            }
        }
        property bool pageRestored: false

        property bool gridReady: false
        readonly property bool shouldPopulateGrid: container.ovFactor > 0.85
                                                   || container.appsProgress > 0.001
                                                   || controller.appsMode
                                                   || (controller.appsGestureInProgress === true)
        function syncPagesModel() {
            const targetCount = gridReady ? Math.max(0, appGridStage.pageCount) : 0
            if (appPagesModel.count === targetCount) {
                return
            }
            const hadItems = appPagesModel.count > 0
            const savedIndex = hadItems
                               ? Math.max(0, currentIndex)
                               : (container.opt.AppGridRememberPage ? controller.lastAppGridPage : 0)
            while (appPagesModel.count < targetCount) {
                appPagesModel.append({ pageSlot: appPagesModel.count })
            }
            while (appPagesModel.count > targetCount) {
                appPagesModel.remove(appPagesModel.count - 1)
            }
            if (targetCount > 0) {
                const targetIndex = Math.min(savedIndex, targetCount - 1)
                if (currentIndex !== targetIndex) {
                    currentIndex = targetIndex
                }
                if (!pageRestored) {
                    positionViewAtIndex(targetIndex, ListView.SnapPosition)
                    pageRestored = true
                }
            }
        }
        onGridReadyChanged: syncPagesModel()
        onShouldPopulateGridChanged: {
            if (shouldPopulateGrid && !gridReady) {
                gridReady = true
            }
        }
        Component.onCompleted: {
            if (shouldPopulateGrid && !gridReady) {
                gridReady = true
            }
            syncPagesModel()
        }

        model: appPagesModel

        delegate: Item {
            id: pageDelegate
            required property int index
            width: appPages.width
            height: appPages.height

            readonly property int countOnPage: appGridStage.itemCountOnPage(pageDelegate.index)
            readonly property bool isTrailingNewPage: appGridStage.draggingGridPage >= 0 && pageDelegate.index === appGridStage.basePageCount

            // Visual drop target hint on the trailing new page while dragging
            Rectangle {
                anchors.centerIn: parent
                width: Math.min(parent.width, Kirigami.Units.gridUnit * 40)
                height: Math.min(parent.height, Kirigami.Units.gridUnit * 22)
                visible: pageDelegate.isTrailingNewPage && pageDelegate.countOnPage === 0
                radius: container.plasmaPopupRadius
                color: container.glassSurfaceSubtle
                border.width: 2
                border.color: container.accentBorder

                Text {
                    anchors.centerIn: parent
                    text: "Drop here to create a new page"
                    font: Kirigami.Theme.defaultFont
                    color: container.sysText
                }
            }

            Grid {
                id: iconGrid
                readonly property var geom: appGridStage.gridGeometryFor(parent.width, parent.height)
                readonly property int cols: geom.cols
                readonly property int rows: geom.rows
                readonly property real cellW: geom.cellW
                readonly property real cellH: geom.cellH

                width: geom.actualW
                height: geom.actualH
                x: geom.gridX
                y: geom.gridY
                columns: cols

                move: Transition {
                    NumberAnimation {
                        properties: "x,y"
                        duration: container.quickDuration
                        easing.type: Easing.OutCubic
                    }
                }

                Repeater {
                    model: appGridStage.isFreePlacement ? (pageDelegate.isTrailingNewPage ? 0 : appGridStage.itemsPerPage) : pageDelegate.countOnPage

                    delegate: Item {
                        id: appTile
                        required property int index
                        readonly property var entry: appGridStage.itemAtPageSlot(pageDelegate.index, index)
                        readonly property bool isFolder: entry.isFolder === true
                        readonly property bool isEmptySlot: entry.isEmpty === true || (!isFolder && (!entry.id || entry.id === ""))
                        readonly property bool isHovered: !isEmptySlot && appGridStage.hoveredGridPage === pageDelegate.index && appGridStage.hoveredGridSlot === index
                        readonly property bool isPressedTile: !isEmptySlot && gridPointerArea.pressed && gridPointerArea.pressPage === pageDelegate.index && gridPointerArea.pressSlot === index && appGridStage.draggingGridPage < 0
                        readonly property bool isBeingDragged: !isEmptySlot && appGridStage.draggingGridPage === pageDelegate.index && appGridStage.draggingGridSlot === index
                        readonly property bool isMergeHover: !isEmptySlot && appGridStage.draggingGridPage >= 0 && appGridStage.hoverIsMerge && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !isBeingDragged
                        readonly property bool isEmptyDropTarget: isEmptySlot && appGridStage.draggingGridPage >= 0 && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !appGridStage.hoverIsMerge
                        readonly property bool isSwapHover: !isEmptySlot && appGridStage.isFreePlacement && appGridStage.draggingGridPage >= 0 && !appGridStage.hoverIsMerge && appGridStage.hoverGridPage === pageDelegate.index && appGridStage.hoverGridSlot === index && !isBeingDragged
                        readonly property real labelReserve: container.showAppLabels
                                                             ? (Kirigami.Units.gridUnit * 1.05 * container.opt.AppLabelLines * appGridStage.labelScale + Kirigami.Units.smallSpacing * 2)
                                                             : 0
                        readonly property real maxAllowedIcon: Math.max(Kirigami.Units.iconSizes.medium,
                                                                       Math.min(iconGrid.cellW - Kirigami.Units.largeSpacing * 2,
                                                                                iconGrid.cellH - Kirigami.Units.smallSpacing * 3 - labelReserve))
                        readonly property real iconSize: Math.max(Kirigami.Units.iconSizes.medium,
                                                                  Math.min(Kirigami.Units.iconSizes.enormous,
                                                                           maxAllowedIcon,
                                                                           Math.round(iconGrid.cellH * 0.46 * container.appGridIconScale)))

                        width: iconGrid.cellW
                        height: iconGrid.cellH

                        Rectangle {
                            anchors.fill: parent
                            anchors.margins: Kirigami.Units.smallSpacing
                            radius: container.plasmaCardRadius
                            opacity: appTile.isBeingDragged ? 0.22 : 1.0
                            color: appTile.isEmptySlot
                                   ? (appTile.isEmptyDropTarget ? container.glassSurfaceSubtle : "transparent")
                                   : (appTile.isMergeHover
                                      ? container.accentTint
                                      : (appTile.isBeingDragged
                                         ? container.glassSurfaceSubtle
                                         : (appTile.isSwapHover
                                            ? container.glassHover
                                            : (appTile.isPressedTile
                                               ? container.accentTint
                                               : (appTile.isHovered ? container.glassHover : "transparent")))))
                            border.width: appTile.isEmptySlot
                                          ? (appTile.isEmptyDropTarget ? 2 : 0)
                                          : ((appTile.isMergeHover || appTile.isBeingDragged || appTile.isSwapHover || appTile.isHovered) ? (appTile.isMergeHover ? 2 : 1) : 0)
                            border.color: appTile.isEmptySlot
                                          ? (appTile.isEmptyDropTarget ? container.accentBorder : "transparent")
                                          : (appTile.isMergeHover
                                             ? container.accentBorder
                                             : ((appTile.isBeingDragged || appTile.isSwapHover)
                                                ? container.sysFocus
                                                : (appTile.isHovered ? Qt.alpha(container.sysHover, 0.55) : "transparent")))
                            scale: appTile.isEmptySlot
                                   ? 1.0
                                   : (appTile.isMergeHover
                                      ? 1.08
                                      : (appTile.isPressedTile ? 0.97 : ((appTile.isHovered || appTile.isSwapHover) ? 1.03 : 1.0)))

                            Behavior on color { ColorAnimation { duration: container.quickDuration } }
                            Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: container.quickDuration } }

                            Column {
                                visible: !appTile.isEmptySlot
                                anchors.centerIn: parent
                                width: parent.width - Kirigami.Units.largeSpacing * 2
                                spacing: Kirigami.Units.smallSpacing * 2

                                Kirigami.Icon {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: appTile.iconSize
                                    height: appTile.iconSize
                                    visible: !appTile.isFolder
                                    source: appTile.entry.iconName || "application-x-executable"
                                }

                                Rectangle {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    width: appTile.iconSize
                                    height: appTile.iconSize
                                    visible: appTile.isFolder
                                    radius: container.plasmaCardRadius
                                    color: container.glassSurface
                                    border.width: 1
                                    border.color: container.glassBorder

                                    Grid {
                                        id: miniPreviewGrid
                                        anchors.centerIn: parent
                                        columns: 2
                                        spacing: Kirigami.Units.smallSpacing
                                        readonly property real miniSize: Math.max(12, Math.floor((parent.width - Kirigami.Units.smallSpacing * 3) / 2))

                                        Repeater {
                                            model: Math.min(4, (appTile.entry.previewIcons || []).length)

                                            Kirigami.Icon {
                                                required property int index
                                                width: miniPreviewGrid.miniSize
                                                height: miniPreviewGrid.miniSize
                                                source: (appTile.entry.previewIcons || [])[index] || "application-x-executable"
                                            }
                                        }
                                    }
                                }

                                Text {
                                    visible: container.showAppLabels
                                    width: parent.width
                                    horizontalAlignment: Text.AlignHCenter
                                    text: appTile.entry.name || ""
                                    font.family: Kirigami.Theme.smallFont.family
                                    font.pointSize: Kirigami.Theme.smallFont.pointSize * appGridStage.labelScale
                                    color: container.sysText
                                    elide: Text.ElideRight
                                    maximumLineCount: container.opt.AppLabelLines
                                    wrapMode: Text.WordWrap
                                }
                            }
                        }
                    }
                }
            }
        }

        // Single pointer-grab MouseArea over appPages prevents drag loss during live swaps or cross-page moves
        MouseArea {
            id: gridPointerArea
            anchors.fill: parent
            z: 10
            hoverEnabled: true
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            enabled: appGridStage.visible && !container.searching && appGridStage.openFolderId === ""
            cursorShape: appGridStage.draggingGridPage >= 0
                         ? Qt.ClosedHandCursor
                         : (appGridStage.hoveredGridSlot >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor)

            property real pressX: 0
            property real pressY: 0
            property bool dragStarted: false
            property int pressPage: -1
            property int pressSlot: -1
            property var pressData: ({})

            onWheel: function(wheel) {
                appGridStage.handleAppGridWheel(wheel)
            }

            onExited: {
                appGridStage.hoveredGridPage = -1
                appGridStage.hoveredGridSlot = -1
            }

            onPressed: function(mouse) {
                if (mouse.button === Qt.RightButton) {
                    dragStarted = false
                    pressPage = -1
                    pressSlot = -1
                    pressData = ({})
                    const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                    appGridStage.openContextMenuAt(mouse.x + appPages.x, mouse.y + appPages.y, hit)
                    return
                }
                if (appGridStage.contextMenuOpen) {
                    appGridStage.closeContextMenu()
                    dragStarted = false
                    pressPage = -1
                    pressSlot = -1
                    pressData = ({})
                    return
                }
                pressX = mouse.x
                pressY = mouse.y
                dragStarted = false
                const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                if (hit.inBounds && hit.slot >= 0) {
                    pressPage = hit.page
                    pressSlot = hit.slot
                    pressData = appGridStage.itemAtPageSlot(hit.page, hit.slot)
                } else {
                    pressPage = -1
                    pressSlot = -1
                    pressData = ({})
                }
            }

            onPositionChanged: function(mouse) {
                if (pressed && appGridStage.hasFolderApi && pressSlot >= 0) {
                    if (!dragStarted) {
                        if (Math.hypot(mouse.x - pressX, mouse.y - pressY) >= 10) {
                            dragStarted = true
                            appGridStage.startGridDrag(pressPage, pressSlot, pressData, mouse.x + appPages.x, mouse.y + appPages.y)
                        }
                    } else {
                        appGridStage.updateGridDrag(mouse.x + appPages.x, mouse.y + appPages.y)
                    }
                    return
                }
                const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                appGridStage.hoveredGridPage = (hit.inBounds && hit.slot >= 0) ? hit.page : -1
                appGridStage.hoveredGridSlot = (hit.inBounds && hit.slot >= 0) ? hit.slot : -1
            }

            onReleased: function(mouse) {
                if (dragStarted) {
                    dragStarted = false
                    pressPage = -1
                    pressSlot = -1
                    appGridStage.finishGridDrag()
                    return
                }
                if (pressSlot >= 0 && containsMouse) {
                    const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                    if (hit.inBounds && hit.slot === pressSlot && hit.page === pressPage) {
                        if (pressData.isFolder === true) {
                            const g = appGridStage.gridGeometry()
                            const col = pressSlot % g.cols
                            const row = Math.floor(pressSlot / g.cols)
                            appGridStage.openFolderOriginX = appPages.x + g.gridX + (col + 0.5) * g.cellW
                            appGridStage.openFolderOriginY = appPages.y + g.gridY + (row + 0.5) * g.cellH
                            appGridStage.openFolderId = pressData.id || ""
                        } else if (appGridStage.hasFolderApi) {
                            controller.launchAppId(pressData.id || "")
                        } else {
                            controller.launchApp(pressPage * appGridStage.itemsPerPage + pressSlot)
                        }
                    }
                }
                pressPage = -1
                pressSlot = -1
            }

            onCanceled: {
                pressPage = -1
                pressSlot = -1
                if (dragStarted) {
                    dragStarted = false
                    appGridStage.cancelGridDrag()
                }
            }
        }
    }

    // Pagination indicator dots (includes trailing '+' drop indicator while dragging)
    Grid {
        id: pageDots
        readonly property bool isVertDots: appGridStage.effectiveDotsPos === 3 || appGridStage.effectiveDotsPos === 4
        columns: isVertDots ? 1 : Math.max(1, appGridStage.pageCount)
        spacing: Kirigami.Units.largeSpacing
        x: {
            if (appGridStage.effectiveDotsPos === 3) {
                return 0
            }
            if (appGridStage.effectiveDotsPos === 4) {
                return parent.width - width
            }
            return (parent.width - width) / 2
        }
        y: {
            if (appGridStage.effectiveDotsPos === 2) {
                return 0
            }
            if (appGridStage.effectiveDotsPos === 1) {
                return parent.height - height
            }
            return (parent.height - height) / 2
        }
        visible: appGridStage.effectiveDotsPos !== 5 && appGridStage.pageCount > 1

        Repeater {
            model: appGridStage.pageCount

            Rectangle {
                required property int index
                readonly property bool isActive: index === appPages.currentIndex
                readonly property bool isTrailingDot: appGridStage.draggingGridPage >= 0 && index === appGridStage.basePageCount
                width: !pageDots.isVertDots && isActive
                       ? Kirigami.Units.gridUnit * 1.2
                       : Kirigami.Units.smallSpacing * 2
                height: pageDots.isVertDots && isActive
                        ? Kirigami.Units.gridUnit * 1.2
                        : Kirigami.Units.smallSpacing * 2
                radius: Math.min(width, height) / 2
                color: isActive
                       ? container.sysAccent
                       : (isTrailingDot
                          ? container.accentTint
                          : Qt.alpha(container.sysText, dotMouse.containsMouse ? 0.65 : 0.34))
                border.width: isTrailingDot ? 1 : 0
                border.color: container.accentBorder

                Behavior on width { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                Behavior on height { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                Behavior on color { ColorAnimation { duration: container.quickDuration } }

                MouseArea {
                    id: dotMouse
                    anchors.fill: parent
                    anchors.margins: -Kirigami.Units.smallSpacing
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: appPages.currentIndex = index
                }
            }
        }
    }

    // Floating drag proxy for App Grid reordering and folder creation
    Rectangle {
        id: gridDragProxy
        visible: appGridStage.draggingGridPage >= 0
        z: 60
        readonly property var proxyGeom: appGridStage.gridGeometry()
        width: Math.min(Kirigami.Units.gridUnit * 8, proxyGeom.cellW)
        height: Math.min(Kirigami.Units.gridUnit * 8, proxyGeom.cellH)
        x: appGridStage.dragX - width / 2
        y: appGridStage.dragY - height / 2
        radius: container.plasmaCardRadius
        color: appGridStage.hoverIsMerge ? container.accentTint : container.glassSurfaceStrong
        border.width: 1
        border.color: appGridStage.hoverIsMerge ? container.accentBorder : container.sysFocus
        opacity: 0.90
        scale: 1.06

        readonly property real labelReserve: container.showAppLabels
                                             ? (Kirigami.Units.gridUnit * 1.05 * container.opt.AppLabelLines * appGridStage.labelScale + Kirigami.Units.smallSpacing * 2)
                                             : 0
        readonly property real maxAllowedIcon: Math.max(Kirigami.Units.iconSizes.medium,
                                                       Math.min(width - Kirigami.Units.largeSpacing * 2,
                                                                height - Kirigami.Units.smallSpacing * 3 - labelReserve))
        readonly property real proxyIconSize: Math.max(Kirigami.Units.iconSizes.medium,
                                                       Math.min(Kirigami.Units.iconSizes.enormous,
                                                                maxAllowedIcon,
                                                                Math.round(height * 0.46 * container.appGridIconScale)))

        Column {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.largeSpacing * 2
            spacing: Kirigami.Units.smallSpacing * 2

            Kirigami.Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: gridDragProxy.proxyIconSize
                height: gridDragProxy.proxyIconSize
                visible: appGridStage.draggingItemData.isFolder !== true
                source: appGridStage.draggingItemData.iconName || "application-x-executable"
            }

            Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                width: gridDragProxy.proxyIconSize
                height: gridDragProxy.proxyIconSize
                visible: appGridStage.draggingItemData.isFolder === true
                radius: container.plasmaCardRadius
                color: container.glassSurface
                border.width: 1
                border.color: container.glassBorder

                Grid {
                    id: proxyMiniGrid
                    anchors.centerIn: parent
                    columns: 2
                    spacing: Kirigami.Units.smallSpacing
                    readonly property real miniSize: Math.max(12, Math.floor((parent.width - Kirigami.Units.smallSpacing * 3) / 2))

                    Repeater {
                        model: Math.min(4, (appGridStage.draggingItemData.previewIcons || []).length)

                        Kirigami.Icon {
                            required property int index
                            width: proxyMiniGrid.miniSize
                            height: proxyMiniGrid.miniSize
                            source: (appGridStage.draggingItemData.previewIcons || [])[index] || "application-x-executable"
                        }
                    }
                }
            }

            Text {
                visible: container.showAppLabels
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: appGridStage.draggingItemData.name || ""
                font.family: Kirigami.Theme.smallFont.family
                font.pointSize: Kirigami.Theme.smallFont.pointSize * appGridStage.labelScale
                color: container.sysText
                elide: Text.ElideRight
                maximumLineCount: container.opt.AppLabelLines
                wrapMode: Text.WordWrap
            }
        }
    }

    // Plasma-styled Folder Popup Overlay
    FolderPopup {
        id: folderPopupOverlay
        container: gridRoot.container
        appGridStage: gridRoot
    }

    // Floating drag proxy when dragging an app inside/out of a folder popup
    Rectangle {
        id: folderDragProxy
        visible: appGridStage.folderDragIndex >= 0
        z: 65
        width: Kirigami.Units.gridUnit * 6.0
        height: Kirigami.Units.gridUnit * 5.6
        x: appGridStage.folderDragX - width / 2
        y: appGridStage.folderDragY - height / 2
        radius: container.plasmaCardRadius
        color: appGridStage.folderDragOutside ? container.accentTint : container.glassSurfaceStrong
        border.width: 1
        border.color: appGridStage.folderDragOutside ? container.accentBorder : container.sysFocus
        opacity: 0.92
        scale: 1.06

        Column {
            anchors.centerIn: parent
            width: parent.width - Kirigami.Units.largeSpacing * 2
            spacing: Kirigami.Units.smallSpacing * 2

            Kirigami.Icon {
                anchors.horizontalCenter: parent.horizontalCenter
                width: Math.round(Kirigami.Units.iconSizes.large * container.opt.FolderIconScalePct / 100.0)
                height: Math.round(Kirigami.Units.iconSizes.large * container.opt.FolderIconScalePct / 100.0)
                source: appGridStage.folderDragApp.iconName || "application-x-executable"
            }

            Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                text: appGridStage.folderDragApp.name || ""
                font.family: Kirigami.Theme.smallFont.family
                font.pointSize: Kirigami.Theme.smallFont.pointSize * appGridStage.labelScale
                color: container.sysText
                elide: Text.ElideRight
                maximumLineCount: container.opt.AppLabelLines
                wrapMode: Text.WordWrap
            }
        }
    }

    // Frosted-glass right-click context menu for App Grid tiles & pages
    GridContextMenu {
        id: gridContextMenuOverlay
        container: gridRoot.container
        appGridStage: gridRoot
    }
}
