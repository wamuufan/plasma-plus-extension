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
    // Created when the first folder is opened; null until then
    readonly property Item folderPopupOverlay: folderLoader.item
    readonly property Item folderTitleInput: folderPopupOverlay ? folderPopupOverlay.folderTitleInput : null
    readonly property Item folderPopup: folderPopupOverlay ? folderPopupOverlay.folderPopup : null
    readonly property Item folderPagesList: folderPopupOverlay ? folderPopupOverlay.folderPagesList : null
    readonly property Item folderScrollView: folderPopupOverlay ? folderPopupOverlay.folderScrollView : null
    readonly property Item folderPointerArea: folderPopupOverlay ? folderPopupOverlay.folderPointerArea : null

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
    readonly property int effectiveDotsPos: container.opt.PageDotsPosition === 0
                                            ? (container.isVerticalAppGrid ? 4 : 1)
                                            : container.opt.PageDotsPosition
    property real openFolderOriginX: width / 2
    property real openFolderOriginY: height / 2

    readonly property bool isFreePlacement: controller.appsModel.freePlacement
    readonly property int layoutRev: controller.appsModel.layoutRevision
    readonly property int itemsPerPage: container.gridCols * container.gridRows
    readonly property int basePageCount: layoutRev >= 0 ? controller.appsModel.pageCount : 1
    readonly property int pageCount: draggingGridPage >= 0 ? (basePageCount + 1) : basePageCount
    onPageCountChanged: {
        appPages.syncPagesModel()
    }

    property string openFolderId: ""
    property bool pendingFocusFolderTitle: false
    readonly property bool effectFolderOpen: controller.folderOpen
    onEffectFolderOpenChanged: {
        if (!effectFolderOpen) {
            closeFolder()
        }
    }
    readonly property bool closeFolderTrigger: !controller.appsMode || container.searching || !controller.overviewActive || !container.foldersEnabled
    onCloseFolderTriggerChanged: {
        if (closeFolderTrigger) {
            closeFolder()
        }
        keySlot = -1
    }

    function closeFolder() {
        if (openFolderId !== "") {
            commitFolderTitle()
            openFolderId = ""
        }
    }

    // Opens a folder as if its icon in the given slot had been clicked
    function openFolderAt(folderId, slot) {
        const g = gridGeometry()
        const s = Math.max(0, slot)
        openFolderOriginX = appPages.x + g.gridX + ((s % g.cols) + 0.5) * g.cellW
        openFolderOriginY = appPages.y + g.gridY + (Math.floor(s / g.cols) + 0.5) * g.cellH
        openFolderId = folderId || ""
    }

    onOpenFolderIdChanged: {
        controller.folderOpen = (openFolderId !== "")
        folderKeyIndex = -1
        if (openFolderId !== "") {
            folderLoader.active = true
        } else if (folderPopupOverlay) {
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
    readonly property var openFolderApps: (openFolderId !== "" && layoutRev >= 0)
                                          ? controller.appsModel.getFolderApps(openFolderId)
                                          : []
    onOpenFolderAppsChanged: {
        if (openFolderId !== "" && openFolderApps.length === 0) {
            openFolderId = ""
        }
    }
    readonly property string openFolderName: layoutRev >= 0 ? controller.appsModel.folderName(openFolderId) : ""

    function commitFolderTitle() {
        if (openFolderId !== "") {
            const t = folderTitleInput.text.trim()
            if (t.length > 0 && t !== openFolderName) {
                controller.appsModel.renameFolder(openFolderId, t)
            }
        }
    }

    function openTile(entry, slot, newInstance) {
        if (entry.isFolder === true) {
            openFolderAt(entry.id, slot)
        } else if (entry.id) {
            container.openApp(entry.id, newInstance)
        }
    }

    function openContextMenuAt(stageX, stageY, hit) {
        if (draggingGridPage >= 0 || container.searching || openFolderId !== "") {
            return
        }
        const model = controller.appsModel
        const page = hit.page
        const slot = hit.slot
        let items = []
        if (hit.inBounds && hit.occupied) {
            const entry = itemAtPageSlot(page, slot)
            if (entry.isFolder === true) {
                if (container.foldersEnabled) {
                    items.push({ label: "Open Folder", icon: "document-open", run: function() { appGridStage.openFolderAt(entry.id, slot) } })
                    items.push({ label: "Rename Folder", icon: "edit-rename", run: function() {
                        appGridStage.openFolderAt(entry.id, slot)
                        appGridStage.focusFolderTitleAfterOpen()
                    } })
                }
                items.push({ label: "Ungroup Folder", icon: "edit-delete-remove", run: function() { model.dissolveFolder(entry.id) } })
            } else {
                items = container.appMenuEntries(entry.id)
                items.push({ isSeparator: true })
                if (container.foldersEnabled) {
                    // The layout may change while the menu is open, so look the application up again
                    const inPlace = function() { return appGridStage.itemAtPageSlot(page, slot).id === entry.id }
                    items.push({ label: "New Folder", icon: "folder-new", run: function() {
                        const folderId = inPlace() ? model.createFolderWithApp(page, slot, "") : ""
                        if (folderId !== "") {
                            appGridStage.openFolderAt(folderId, slot)
                            appGridStage.focusFolderTitleAfterOpen()
                        }
                    } })
                    for (const folder of model.listFolders()) {
                        items.push({ label: "Add to \"" + folder.name + "\"", icon: "folder", run: function() {
                            if (inPlace()) {
                                model.addAppToFolder(page, slot, folder.id)
                            }
                        } })
                    }
                }
                items.push({ label: "Hide from App Grid", icon: "view-hidden", run: function() { model.hideApp(entry.id) } })
            }
        }
        items.push({ isSeparator: true })
        if (container.opt.ShowSortPageContextMenu) {
            items.push({ label: "Sort This Page (A–Z)", icon: "view-sort-ascending", run: function() { model.sortPage(page) } })
        }
        if (model.userHiddenCount() > 0) {
            items.push({ label: "Show Hidden Applications (" + model.userHiddenCount() + ")", icon: "view-visible", run: function() { model.unhideAllApps() } })
        }
        const pos = appGridStage.mapToItem(container, stageX, stageY)
        container.menu.open(pos.x, pos.y, items)
    }

    // =========================================================================
    // KEYBOARD
    // =========================================================================
    property int keySlot: -1 // selected with the arrow keys, on the current page
    property int folderKeyIndex: -1

    function isOccupied(page, slot) {
        const entry = itemAtPageSlot(page, slot)
        return entry.isEmpty !== true && Boolean(entry.id)
    }

    // First occupied slot from start in steps, or -1
    function findSlot(page, start, step) {
        for (let s = start; s >= 0 && s < itemsPerPage; s += step) {
            if (isOccupied(page, s)) {
                return s
            }
        }
        return -1
    }

    function turnPage(step) {
        let next = appPages.currentIndex + step
        if (container.opt.AppGridWrapPages && draggingGridPage < 0 && basePageCount > 1) {
            next = (next + basePageCount) % basePageCount
        }
        if (next < 0 || next >= pageCount || next === appPages.currentIndex) {
            return false
        }
        appPages.currentIndex = next
        return true
    }

    function selectOnPage(slot) {
        keySlot = slot
        hoveredGridSlot = -1
    }

    // Moves on to the next page and selects its first (or last) application
    function selectAcrossPages(step) {
        if (turnPage(step)) {
            selectOnPage(step > 0 ? findSlot(appPages.currentIndex, 0, 1) : findSlot(appPages.currentIndex, itemsPerPage - 1, -1))
        }
    }

    // The occupied slot in the next row that has one, as close as possible to the same column
    function slotInNextRow(step) {
        const cols = container.gridCols
        const col = keySlot % cols
        for (let row = Math.floor(keySlot / cols) + step; row >= 0 && row < container.gridRows; row += step) {
            for (let offset = 0; offset < cols; ++offset) {
                for (const c of [col - offset, col + offset]) {
                    if (c >= 0 && c < cols && isOccupied(appPages.currentIndex, row * cols + c)) {
                        return row * cols + c
                    }
                }
            }
        }
        return -1
    }

    function handleKey(event) {
        const page = appPages.currentIndex
        if (openFolderId !== "") {
            return handleFolderKey(event)
        }
        if (event.key === Qt.Key_PageDown || event.key === Qt.Key_PageUp) {
            turnPage(event.key === Qt.Key_PageDown ? 1 : -1)
            return true
        }
        const isArrow = event.key === Qt.Key_Left || event.key === Qt.Key_Right || event.key === Qt.Key_Up || event.key === Qt.Key_Down
        if (!container.opt.KeyboardNavigation) {
            // Arrow keys turn pages
            const back = event.key === Qt.Key_Left || (container.isVerticalAppGrid && event.key === Qt.Key_Up)
            const forward = event.key === Qt.Key_Right || (container.isVerticalAppGrid && event.key === Qt.Key_Down)
            if (back || forward) {
                turnPage(forward ? 1 : -1)
            }
            return back || forward
        }
        if (isArrow && (keySlot < 0 || !isOccupied(page, keySlot))) {
            selectOnPage(findSlot(page, 0, 1))
            return true
        }
        let slot = -1
        switch (event.key) {
        case Qt.Key_Right:
        case Qt.Key_Left: {
            const step = event.key === Qt.Key_Right ? 1 : -1
            slot = findSlot(page, keySlot + step, step)
            if (slot >= 0) {
                selectOnPage(slot)
            } else {
                selectAcrossPages(step)
            }
            return true
        }
        case Qt.Key_Down:
        case Qt.Key_Up: {
            const step = event.key === Qt.Key_Down ? 1 : -1
            slot = slotInNextRow(step)
            if (slot >= 0) {
                selectOnPage(slot)
            } else if (container.isVerticalAppGrid) {
                selectAcrossPages(step)
            }
            return true
        }
        case Qt.Key_Home:
            selectOnPage(findSlot(page, 0, 1))
            return true
        case Qt.Key_End:
            selectOnPage(findSlot(page, itemsPerPage - 1, -1))
            return true
        case Qt.Key_Return:
        case Qt.Key_Enter:
        case Qt.Key_Menu:
            if (keySlot < 0 || !isOccupied(page, keySlot)) {
                return false
            }
            if (event.key === Qt.Key_Menu) {
                const g = gridGeometry()
                openContextMenuAt(appPages.x + g.gridX + ((keySlot % g.cols) + 0.5) * g.cellW,
                                  appPages.y + g.gridY + (Math.floor(keySlot / g.cols) + 0.5) * g.cellH,
                                  { page: page, slot: keySlot, inBounds: true, occupied: true })
            } else {
                openTile(itemAtPageSlot(page, keySlot), keySlot, Boolean(event.modifiers & Qt.ControlModifier))
            }
            return true
        }
        return false
    }

    function handleFolderKey(event) {
        const count = openFolderApps.length
        const steps = {}
        steps[Qt.Key_Right] = 1
        steps[Qt.Key_Left] = -1
        steps[Qt.Key_Down] = folderPopup.folderCols
        steps[Qt.Key_Up] = -folderPopup.folderCols
        steps[Qt.Key_PageDown] = folderPopup.itemsPerFolderPage
        steps[Qt.Key_PageUp] = -folderPopup.itemsPerFolderPage
        const step = steps[event.key]
        if (step !== undefined && container.opt.KeyboardNavigation && count > 0) {
            folderHoveredIndex = -1
            folderKeyIndex = folderKeyIndex < 0 ? 0 : Math.max(0, Math.min(count - 1, folderKeyIndex + step))
            folderPopupOverlay.showIndex(folderKeyIndex)
            return true
        }
        if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) && folderKeyIndex >= 0 && folderKeyIndex < count) {
            container.openApp(openFolderApps[folderKeyIndex].id, Boolean(event.modifiers & Qt.ControlModifier))
            return true
        }
        return false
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
        const gridW = Math.max(cols * 48, Math.floor(availW * container.opt.AppGridWidthPct / 100.0))
        const gridH = Math.max(rows * 48, Math.floor(availH * container.opt.AppGridHeightPct / 100.0))
        const cellW = Math.max(1, Math.floor(gridW / cols))
        const cellH = Math.max(1, Math.floor(gridH / rows))
        const actualW = cellW * cols
        const actualH = cellH * rows
        let gridX = (availW - actualW) / 2
        if (container.opt.AppGridHAlignment === 1) {
            gridX = 0
        } else if (container.opt.AppGridHAlignment === 2) {
            gridX = availW - actualW
        }
        let gridY = (availH - actualH) / 2
        if (container.opt.AppGridVAlignment === 1) {
            gridY = 0
        } else if (container.opt.AppGridVAlignment === 2) {
            gridY = availH - actualH
        }
        return { cols: cols, rows: rows, cellW: cellW, cellH: cellH, actualW: actualW, actualH: actualH, gridX: gridX, gridY: gridY }
    }

    function gridGeometry() {
        return gridGeometryFor(appPages.width, appPages.height)
    }

    function itemCountOnPage(p) {
        return layoutRev >= 0 ? controller.appsModel.pageItemCount(p) : 0
    }

    function itemAtPageSlot(p, s) {
        return (layoutRev >= 0 ? controller.appsModel.getPageItem(p, s) : ({})) || ({})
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
        keySlot = -1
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

        if (srcP < 0 || srcS < 0) {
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
        controller.appsModel.compactEmptyPages()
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
        if (hit && hit.idx !== folderDragIndex && !swapCooldownTimer.running && openFolderId !== "") {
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

        if (fid === "" || src < 0) {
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

        if (Math.abs(wheelAccum) >= 35) {
            const step = wheelAccum < 0 ? 1 : -1
            wheelAccum = 0
            if (turnPage(step) && wheelCooldown.interval > 0) {
                wheelCooldown.restart()
            }
        }
    }

    Timer {
        id: wheelCooldown
        interval: container.opt.AppGridWheelCooldownMs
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
            container.menu.close()
            appGridStage.keySlot = -1
            if (pageRestored) {
                controller.lastAppGridPage = Math.max(0, currentIndex)
            }
        }
        property bool pageRestored: false

        property bool gridReady: false
        // Creating all icons takes a few frames. Do it once the overview has opened, not on the way.
        readonly property bool shouldPopulateGrid: container.ovFactor > 0.999
                                                   || container.appsProgress > 0.001
                                                   || controller.appsMode
                                                   || controller.appsGestureInProgress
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

            // Only the page in view is needed for the opening animation; the others follow when it is over
            readonly property bool mayPopulate: ListView.isCurrentItem || container.appGridReveal > 0.999
            property bool populated: false
            onMayPopulateChanged: populated = populated || mayPopulate
            Component.onCompleted: populated = populated || mayPopulate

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
                    model: !pageDelegate.populated
                           ? 0
                           : (appGridStage.isFreePlacement ? (pageDelegate.isTrailingNewPage ? 0 : appGridStage.itemsPerPage) : pageDelegate.countOnPage)

                    delegate: Item {
                        id: appTile
                        required property int index
                        readonly property var entry: appGridStage.itemAtPageSlot(pageDelegate.index, index)
                        readonly property bool isFolder: entry.isFolder === true
                        readonly property bool isEmptySlot: entry.isEmpty === true || (!isFolder && (!entry.id || entry.id === ""))
                        readonly property bool isKeySelected: appGridStage.keySlot === index && !isEmptySlot && appPages.currentIndex === pageDelegate.index
                        readonly property bool isHovered: isKeySelected || (!isEmptySlot && appGridStage.hoveredGridPage === pageDelegate.index && appGridStage.hoveredGridSlot === index)
                        readonly property bool isRunning: container.opt.ShowRunningIndicators && !isFolder && !isEmptySlot && container.runningApps[entry.id] !== undefined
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
                                          : ((appTile.isMergeHover || appTile.isKeySelected)
                                             ? container.accentBorder
                                             : ((appTile.isBeingDragged || appTile.isSwapHover)
                                                ? container.sysFocus
                                                : (appTile.isHovered ? Qt.alpha(container.sysHover, 0.55) : "transparent")))
                            scale: appTile.isEmptySlot
                                   ? 1.0
                                   : (appTile.isMergeHover
                                      ? 1.08
                                      : (appTile.isPressedTile ? 0.97 : ((appTile.isHovered || appTile.isSwapHover) ? container.opt.AppHoverScalePct / 100.0 : 1.0)))

                            Behavior on color { ColorAnimation { duration: container.quickDuration } }
                            Behavior on scale { NumberAnimation { duration: container.quickDuration; easing.type: Easing.OutCubic } }
                            Behavior on opacity { NumberAnimation { duration: container.quickDuration } }

                            Rectangle {
                                visible: appTile.isRunning
                                anchors.horizontalCenter: parent.horizontalCenter
                                anchors.bottom: parent.bottom
                                anchors.bottomMargin: Kirigami.Units.smallSpacing
                                width: Kirigami.Units.smallSpacing * 3
                                height: Math.max(3, Kirigami.Units.smallSpacing * 0.75)
                                radius: height / 2
                                color: container.sysAccent
                            }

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

                                Loader {
                                    anchors.horizontalCenter: parent.horizontalCenter
                                    active: appTile.isFolder
                                    visible: active
                                    sourceComponent: FolderPreview {
                                        container: gridRoot.container
                                        width: appTile.iconSize
                                        height: appTile.iconSize
                                        icons: appTile.entry.previewIcons || []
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
            acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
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
                if (dragStarted) {
                    return // another button while an icon is being dragged
                }
                if (mouse.button === Qt.RightButton) {
                    pressPage = -1
                    pressSlot = -1
                    pressData = ({})
                    const hit = appGridStage.gridSlotAtLocal(mouse.x, mouse.y)
                    appGridStage.openContextMenuAt(mouse.x + appPages.x, mouse.y + appPages.y, hit)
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
                appGridStage.keySlot = -1
                if (pressed && pressSlot >= 0) {
                    if (!dragStarted) {
                        if ((mouse.buttons & Qt.LeftButton) && Math.hypot(mouse.x - pressX, mouse.y - pressY) >= container.opt.DragStartDistance) {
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
                if (dragStarted && (mouse.buttons & Qt.LeftButton)) {
                    return // some other button; the drag goes on
                }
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
                        appGridStage.openTile(pressData, pressSlot, mouse.button === Qt.MiddleButton || Boolean(mouse.modifiers & Qt.ControlModifier))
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

            FolderPreview {
                anchors.horizontalCenter: parent.horizontalCenter
                container: gridRoot.container
                width: gridDragProxy.proxyIconSize
                height: gridDragProxy.proxyIconSize
                visible: appGridStage.draggingItemData.isFolder === true
                icons: appGridStage.draggingItemData.previewIcons || []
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
    Loader {
        id: folderLoader
        anchors.fill: parent
        z: 40
        active: false
        sourceComponent: FolderPopup {
            container: gridRoot.container
            appGridStage: gridRoot
        }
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
}
