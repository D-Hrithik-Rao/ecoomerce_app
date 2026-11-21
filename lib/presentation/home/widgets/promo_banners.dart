import 'package:babli_fashion/common/helper/navigator/app_navigator.dart';
import 'package:babli_fashion/core/configs/theme/theme_extensions.dart';
import 'package:babli_fashion/domain/banner/entity/banner.dart';
import 'package:babli_fashion/domain/category/entity/category.dart';
import 'package:babli_fashion/domain/category/usecases/get_categories.dart';
import 'package:babli_fashion/presentation/all_categories/pages/all_categories.dart';
import 'package:babli_fashion/presentation/category_products/pages/category_products.dart';
import 'package:babli_fashion/service_locator.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../bloc/banners_display_cubit.dart';

/// Swipeable promotional banners managed in the admin panel. Hidden when
/// there are no active banners.
class PromoBanners extends StatelessWidget {
  const PromoBanners({super.key});

  static const height = 168.0;

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (context) => BannersDisplayCubit()..displayBanners(),
      child: BlocBuilder<BannersDisplayCubit, BannersDisplayState>(
        builder: (context, state) {
          if (state is BannersLoaded && state.banners.isNotEmpty) {
            return Padding(
              padding: const EdgeInsets.only(top: 24),
              child: _BannerCarousel(banners: state.banners),
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }
}

class _BannerCarousel extends StatefulWidget {
  final List<BannerEntity> banners;
  const _BannerCarousel({required this.banners});

  @override
  State<_BannerCarousel> createState() => _BannerCarouselState();
}

class _BannerCarouselState extends State<_BannerCarousel> {
  int _page = 0;

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var banners = widget.banners;
    return Column(
      children: [
        SizedBox(
          height: PromoBanners.height,
          child: PageView.builder(
            itemCount: banners.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: BannerCard(banner: banners[index]),
            ),
          ),
        ),
        if (banners.length > 1) ...[
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < banners.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  height: 6,
                  width: i == _page ? 18 : 6,
                  decoration: BoxDecoration(
                    color: i == _page
                      ? (context.isDarkMode ? palette.textEmphasis : palette.primary)
                      : palette.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One banner: text on the left and the picture on the right, or the picture
/// alone when the banner has no title (its artwork carries the text). Also
/// used as the live preview in the admin banner editor.
class BannerCard extends StatelessWidget {
  final BannerEntity banner;

  /// False in the admin preview: tapping does nothing.
  final bool interactive;

  const BannerCard({required this.banner, this.interactive = true, super.key});

  /// Opens the banner's category; a banner without one (or whose category
  /// was deleted) opens all categories, so "Shop Now" always leads somewhere.
  Future<void> _open(BuildContext context) async {
    var categoryId = banner.categoryId.trim();
    if (categoryId.isEmpty) {
      AppNavigator.push(context, const AllCategoriesPage());
      return;
    }
    var result = await sl<GetCategoriesUseCase>().call();
    if (!context.mounted) return;
    CategoryEntity ? category;
    result.fold((_) {}, (data) {
      for (var item in List.from(data)) {
        if (item is CategoryEntity && item.categoryId == categoryId) category = item;
      }
    });
    if (category == null) {
      AppNavigator.push(context, const AllCategoriesPage());
      return;
    }
    AppNavigator.push(context, CategoryProductsPage(categoryEntity: category!));
  }

  @override
  Widget build(BuildContext context) {
    var palette = context.palette;
    var radius = BorderRadius.circular(20);
    var card = banner.hasText ? _withText(context) : _imageOnly(context);
    return Semantics(
      button: interactive,
      label: banner.hasText ? banner.title : 'Promotion',
      child: Material(
        color: palette.primarySoft,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: interactive ? () => _open(context) : null,
          child: SizedBox(height: PromoBanners.height, width: double.infinity, child: card),
        ),
      ),
    );
  }

  Widget _withText(BuildContext context) {
    var palette = context.palette;
    return Row(
      children: [
        Expanded(
          flex: 11,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  banner.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 20,
                    height: 1.15,
                    color: palette.textEmphasis,
                  ),
                ),
                if (banner.subtitle.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Text(
                    banner.subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, height: 1.3, color: palette.textMuted),
                  ),
                ],
                if (banner.buttonText.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  _button(context),
                ],
              ],
            ),
          ),
        ),
        Expanded(
          flex: 9,
          child: _image(context),
        ),
      ],
    );
  }

  Widget _imageOnly(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        _image(context),
        if (banner.buttonText.isNotEmpty)
          Positioned(left: 16, bottom: 16, child: _button(context)),
      ],
    );
  }

  Widget _button(BuildContext context) {
    var palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
      decoration: BoxDecoration(
        color: palette.primary,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        banner.buttonText,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: palette.onPrimary, fontSize: 13, fontWeight: FontWeight.w500),
      ),
    );
  }

  Widget _image(BuildContext context) {
    var palette = context.palette;
    var placeholder = Center(child: Icon(Icons.image_outlined, size: 36, color: palette.iconMuted));
    if (banner.image.trim().isEmpty) return placeholder;
    return Image.network(
      banner.image.trim(),
      fit: BoxFit.cover,
      height: PromoBanners.height,
      errorBuilder: (context, error, stackTrace) => placeholder,
    );
  }
}
